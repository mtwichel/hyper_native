import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, reply, type LogEntry } from "hyper-native";

/** Sends one request of each kind, and returns what was printed. */
async function run(t: TestContext, log?: false | ((entry: LogEntry) => void)) {
  const printed = t.mock.method(console, "log", () => {}).mock;
  const errors = t.mock.method(console, "error", () => {}).mock;
  const app = new HyperServer({ log, maxBodyBytes: 10 });
  app.use(({ url }, next) => {
    if (url.pathname === "/broken") throw new Error("broken");
    return url.pathname === "/file" ? { status: 200, headers: {} } : next();
  });
  app.get("/callback", async () => {
    await new Promise((resolve) => setTimeout(resolve, 20));
    return <screen />;
  });
  app.get("/x/:id", () => reply(<screen />, { cache: { maxAge: 1 } }));
  app.get("/fails", () => { throw new Error("fails"); });
  const server = await app.listen(0);
  t.after(() => server.close());
  const send = (path: string, options?: RequestInit) => fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}${path}`, options);
  await send("/callback?code=secret&state=secret");
  const tag = (await send("/x/1")).headers.get("etag")!;
  await send("/x/1", { headers: { "If-None-Match": tag } });
  await send("/x/1", { method: "HEAD" });
  await send("/x/%zz?q=secret");
  await send("/nope?q=secret");
  await send("/x/1", { method: "POST" });
  await send("/x/1", { method: "POST", body: "more than ten bytes" });
  await send("/fails");
  await send("/broken");
  await send("/file");
  return { printed: printed.calls.map((call) => call.arguments.join(" ")), errors: errors.calls.map((call) => String(call.arguments[0])) };
}

const lines = [
  "GET /callback 200", "GET /x/1 200", "GET /x/1 304", "HEAD /x/1 200", "GET /x/%zz 400", "GET /nope 404", "POST /x/1 405",
  "POST /x/1 413", "GET /fails 500", "GET /broken 500",
];

test("the log has each request, without its query", async (t) => {
  assert.deepEqual((await run(t)).printed, lines);
});

test("an app's own function gets the same, and how long it took", async (t) => {
  const entries: LogEntry[] = [];
  assert.deepEqual((await run(t, (entry) => entries.push(entry))).printed, []);
  assert.deepEqual(entries.map(({ method, path, status }) => `${method} ${path} ${status}`), lines);
  assert.ok(entries[0].took >= 15 && entries[0].took < 5000, String(entries[0].took));
});

test("it can be turned off, and errors are still told", async (t) => {
  assert.deepEqual(await run(t, false), { printed: [], errors: ["Error: fails", "Error: broken"] });
});

test("one that fails doesn't take the answer with it", async (t) => {
  const { errors } = await run(t, () => { throw new Error("full disk"); });
  assert.equal(errors.filter((error) => error === "Error: full disk").length, lines.length);
});
