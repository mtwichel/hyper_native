import assert from "node:assert/strict";
import { connect, type AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperServer, reply, type LogEntry, type UploadedFile } from "hyper-native";

function makeApp(t: TestContext) {
  const errors = t.mock.method(console, "error", () => {}).mock;
  const entries: LogEntry[] = [];
  const app = new HyperServer<string>({
    log: (entry) => entries.push(entry),
    maxBodyBytes: 1000,
    auth: { user: ({ cookies, token }) => cookies.session ?? token, signedOut: () => <app href="/sign-in" /> },
    onError: (error, { path, user, form }) =>
      reply(<screen title={`${(error as Error).message} ${path} ${user} ${form.get("a")}`} />, { status: path === "/refused" ? 409 : 500 }),
  });
  app.use(async (request, next) => {
    if (request.url.pathname === "/broken" || request.url.pathname === "/refused") throw new Error("middleware");
    const response = await next();
    if (request.url.pathname === "/late") throw new Error("late");
    return { ...response, headers: { ...response.headers, "X-Method": request.method, "X-Bytes": String(request.bytes.length) } };
  });
  app.get("/late", () => <screen />);
  app.get("/me", ({ user, query }) => reply(<screen title={`Zoë ${user} ${query.get("q")}`} />, {
    cache: { staleIfError: 60 }, groups: ["me"], cookies: { a: "1", b: { value: "2", maxAge: 5 } }, headers: { "X-List": ["1", "2"] },
  }));
  app.post("/send", ({ form, files }) => {
    const about = ({ field, name, type, content }: UploadedFile) => `${field} ${name} ${type} ${[...content]}`;
    return <text>{`${[...form]} ${files.map(about)}`}</text>;
  });
  app.delete("/me", () => reply(undefined, { close: "root" }));
  app.public.get("/header", () => reply(<screen />, { headers: { "not a name": "1" } }));
  return { app, errors, entries };
}

const damaged = { "Content-Type": "multipart/form-data; boundary=x" };
const files = () => {
  const form = new FormData();
  form.append("note", "é");
  form.append("photo", new File([new Uint8Array([0, 255])], "a.png", { type: "image/png" }));
  return form;
};
const requests: [string, () => RequestInit][] = [
  ["/me?q=%C3%A9", () => ({})],
  ["/me", () => ({ method: "HEAD" })],
  ["/me", () => ({ method: "DELETE" })],
  ["/me", () => ({ method: "PUT", body: "a=1" })],
  ["/me/%zz", () => ({})],
  ["/nope", () => ({})],
  ["/send", () => ({ method: "POST", body: new URLSearchParams({ a: "1", b: "é &" }) })],
  ["/send", () => ({ method: "POST", body: files() })],
  ["/send", () => ({ method: "POST", body: "nonsense", headers: damaged })],
  ["/send", () => ({ method: "POST", body: "a".repeat(1000) })],
  ["/send", () => ({ method: "POST", body: "a".repeat(1001) })],
  ["/me", () => ({ headers: { Authorization: "" } })],
  ["/broken", () => ({ method: "POST", body: "a=1" })],
  ["/broken", () => ({ method: "POST", body: "nonsense", headers: damaged })],
  ["/broken", () => ({ method: "HEAD" })],
  ["/late", () => ({})],
  ["/header", () => ({})],
];

test("a standard request gets the same answer as over a port", async (t) => {
  const { app, entries } = makeApp(t);
  const server = await app.listen(0);
  t.after(() => server.close());
  const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const read = async (response: Response) => {
    const headers = [...response.headers].filter(([name]) => !["date", "connection", "keep-alive", "transfer-encoding"].includes(name));
    return { status: response.status, headers, cookies: response.headers.getSetCookie(), body: await response.text() };
  };
  const seen: number[] = [];
  for (const [path, options] of requests) {
    const init = () => ({ ...options(), headers: { Authorization: "Bearer zoe", ...options().headers } });
    const direct = await read(await app.fetch(new Request(`http://shop.test${path}`, init())));
    assert.deepEqual(direct, await read(await fetch(origin + path, init())), `${init().method} ${path}`);
    const [one, other] = entries.splice(0);
    assert.deepEqual({ ...one, took: 0 }, { ...other, took: 0 });
    assert.equal(one.status, direct.status);
    seen.push(direct.status);
  }
  assert.deepEqual(seen, [200, 200, 204, 405, 400, 404, 200, 200, 400, 200, 413, 401, 500, 500, 500, 500, 500]);
});

test("it has the headers, every cookie and the body", async (t) => {
  const { app } = makeApp(t);
  const response = await app.fetch(new Request("https://shop.test/me?q=1", { headers: { Cookie: "session=ada; x=y" } }));
  assert.equal(await response.text(), '<screen title="Zoë ada 1"/>');
  assert.equal(response.headers.get("cache-groups"), '"me"');
  assert.equal(response.headers.get("x-method"), "GET");
  assert.deepEqual(response.headers.getSetCookie(), [
    "a=1; Path=/; HttpOnly; SameSite=Lax; Secure", "b=2; Path=/; HttpOnly; SameSite=Lax; Max-Age=5; Secure",
  ]);
  const { fetch } = app;
  assert.equal((await fetch(new Request("https://shop.test/me"))).status, 401);
});

test("an error in middleware reaches onError, with the request", async (t) => {
  const { app, errors } = makeApp(t);
  const send = async (path: string, options?: RequestInit) => {
    const response = await app.fetch(new Request(`http://shop.test${path}`, options));
    return [response.status, await response.text()];
  };
  assert.deepEqual(await send("/broken", { method: "POST", body: new URLSearchParams({ a: "1" }) }),
    [500, '<screen title="middleware /broken undefined 1"/>']);
  assert.deepEqual(await send("/late", { headers: { Cookie: "session=ada" } }), [500, '<screen title="late /late ada null"/>']);
  assert.equal(errors.callCount(), 2);
  assert.deepEqual(await send("/refused"), [409, '<screen title="middleware /refused undefined null"/>']);
  assert.equal(errors.callCount(), 2);
});

test("a client that hangs up, or sends what the standard forbids, breaks nothing", async (t) => {
  const { app, errors, entries } = makeApp(t);
  const server = await app.listen(0);
  t.after(() => server.close());
  const { port } = server.address() as AddressInfo;
  const socket = connect(port, "127.0.0.1");
  socket.write("POST /send HTTP/1.1\r\nHost: a\r\nContent-Length: 100\r\n\r\nhalf");
  await wait(50);
  socket.destroy();
  const other = connect(port, "127.0.0.1");
  other.end("TRACE /me?q=1 HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n");
  let answer = "";
  for await (const chunk of other) answer += chunk;
  assert.match(answer, /^HTTP\/1.1 501 /);
  await wait(50);
  assert.deepEqual(entries.map(({ method, path, status }) => `${method} ${path} ${status}`).sort(), ["POST /send 400", "TRACE /me 501"]);
  assert.equal(errors.callCount(), 0);
  assert.equal((await fetch(`http://127.0.0.1:${port}/nope`)).status, 404);
});
