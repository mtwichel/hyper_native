import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, type Request } from "hyper-native";

async function start(t: TestContext, maxBodyBytes?: number) {
  t.mock.method(console, "log", () => {});
  const got: Request[] = [];
  const app = new HyperServer({ maxBodyBytes });
  app.post("/send", (request) => {
    got.push(request);
    return <text>Thanks</text>;
  });
  const server = await app.listen(0);
  t.after(() => server.close());
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/send`;
  return { got, send: (body: BodyInit, headers = {}) => fetch(url, { method: "POST", body, headers }) };
}

test("a handler gets each file with its name, type and content", async (t) => {
  const { got, send } = await start(t);
  const content = Uint8Array.from({ length: 256 }, (_, i) => i);
  const form = new FormData();
  form.append("note", "Zoë & co");
  form.append("tag", "a");
  form.append("tag", "b");
  form.append("photo", new File([content], 'é "1".png', { type: "image/png" }));
  assert.equal((await send(form)).status, 200);
  assert.equal(got[0].form.get("note"), "Zoë & co");
  assert.deepEqual(got[0].form.getAll("tag"), ["a", "b"]);
  assert.deepEqual(got[0].files, [{ field: "photo", name: 'é "1".png', type: "image/png", content: Buffer.from(content) }]);
});

test("other forms have no files, and a damaged one gets a 400", async (t) => {
  const { got, send } = await start(t);
  await send(new URLSearchParams({ a: "1" }));
  assert.deepEqual([got[0].form.get("a"), got[0].files], ["1", []]);
  const type = { "Content-Type": "multipart/form-data; boundary=x" };
  assert.equal((await send("--x--\r\n", type)).status, 200);
  assert.deepEqual([[...got[1].form], got[1].files], [[], []]);
  assert.equal((await send("nonsense", type)).status, 400);
  assert.equal(got.length, 2);
});

test("a body may have 1 MB, or as much as the app says", async (t) => {
  const standard = await start(t);
  const large = await start(t, 3_000_000);
  const form = new FormData();
  form.append("file", new File([new Uint8Array(2_000_000)], "a.bin"));
  assert.equal((await standard.send(form)).status, 413);
  assert.equal(standard.got.length, 0);
  assert.equal((await standard.send("a".repeat(1_000_000))).status, 200);
  assert.equal((await large.send(form)).status, 200);
  assert.equal(large.got[0].files[0].content.length, 2_000_000);
  assert.equal((await large.send(new Uint8Array(20_000_000))).status, 413);
});

test("an upload says where a file may go", () => {
  const answer = <upload url="https://storage.test/a?b=1&c=2" ref="a"><header name="Content-Type" value="image/png" /></upload>;
  assert.equal(String(answer), '<upload url="https://storage.test/a?b=1&amp;c=2" ref="a"><header name="Content-Type" value="image/png"/></upload>');
});
