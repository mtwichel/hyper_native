import assert from "node:assert/strict";
import { request } from "node:http";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, reply } from "hyper-native";

async function start(t: TestContext) {
  t.mock.method(console, "log", () => {});
  const errors = t.mock.method(console, "error", () => {}).mock;
  const app = new HyperServer();
  app.get("/x/:id", ({ params, method }) =>
    reply(<screen title={`${params.id} é ${method}`} />, { groups: ["x"], cache: { staleIfError: 60 }, cookies: { seen: "1" } }));
  app.delete("/x/:id", () => reply(undefined));
  app.post("/x/new", () => reply(undefined));
  app.post("/only", () => reply(undefined));
  const server = await app.listen(0);
  t.after(() => server.close());
  const { port } = server.address() as AddressInfo;
  /** As it is, where `fetch` would tidy up the path. */
  const send = (method: string, path: string, headers = {}) =>
    new Promise<{ status?: number; headers: Record<string, unknown>; body: string }>((resolve, reject) => {
      request({ port, host: "127.0.0.1", method, path, headers }, async (response) => {
        let body = "";
        for await (const chunk of response) body += chunk;
        const { date, ...rest } = response.headers;
        resolve({ status: response.statusCode, headers: rest, body });
      }).on("error", reject).end();
    });
  return { send, errors };
}

test("a path that can't be decoded is a 400, and no error", async (t) => {
  const { send, errors } = await start(t);
  for (const path of ["/x/%E0%A4%A", "/x/%", "/nothing/%zz"]) assert.equal((await send("GET", path)).status, 400, path);
  for (const path of ["//", "//x/1", "/x//1"]) assert.equal((await send("GET", path)).status, 404, path);
  assert.equal((await send("GET", "/x/%C3%A9%2F1")).status, 200);
  assert.equal(errors.callCount(), 0);
});

test("another method on a known path is a 405 that says which there are", async (t) => {
  const { send } = await start(t);
  const allowed = async (method: string, path: string) => {
    const { status, headers, body } = await send(method, path);
    assert.deepEqual([status, body], [405, ""]);
    return headers.allow;
  };
  assert.equal(await allowed("PUT", "/x/1"), "GET, HEAD, DELETE");
  assert.equal(await allowed("PATCH", "/x/new"), "GET, HEAD, DELETE, POST");
  assert.equal(await allowed("HEAD", "/only"), "POST");
  assert.equal((await send("PUT", "/nothing")).status, 404);
});

test("a HEAD answers as a GET does, without the body", async (t) => {
  const { send } = await start(t);
  const get = await send("GET", "/x/1");
  assert.equal(get.body, '<screen title="1 é GET"/>');
  assert.equal(get.headers["content-length"], String(Buffer.byteLength(get.body)));
  assert.deepEqual(await send("HEAD", "/x/1"), { ...get, body: "" });
  const tag = { "If-None-Match": get.headers.etag };
  assert.deepEqual(await send("HEAD", "/x/1", tag), await send("GET", "/x/1", tag));
  assert.equal((await send("HEAD", "/nothing")).status, 404);
});

test("a slash at the end makes another path", async (t) => {
  const { send } = await start(t);
  assert.equal((await send("GET", "/x/1/")).status, 404);
});
