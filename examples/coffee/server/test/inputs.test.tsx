import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { HyperServer } from "hyper-native";

test("line breaks and tabs in a value survive XML", () => {
  assert.equal(String(<text-area name="notes" value={"a\r\nb\n\tc"} />), '<text-area name="notes" value="a&#10;b&#10;&#9;c"/>');
});

test("a list of values has one on each line", () => {
  assert.equal(String(<multi-picker name="extra" value={["oat", "a, b"]} />), '<multi-picker name="extra" value="oat&#10;a, b"/>');
});

test("a handler tells a cleared multi-picker from one that was not sent", async (t) => {
  t.mock.method(console, "log", () => {});
  const got: (string[] | undefined)[] = [];
  const app = new HyperServer();
  app.post("/extras", ({ form }) => {
    got.push(form.has("extra-sent") ? form.getAll("extra") : undefined);
    return <text>Saved</text>;
  });
  const server = await app.listen(0);
  t.after(() => server.close());
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/extras`;
  for (const body of ["extra-sent=true&extra=oat&extra=soy", "extra-sent=true", "name=Ada"]) {
    await fetch(url, { method: "POST", body, headers: { "Content-Type": "application/x-www-form-urlencoded" } });
  }
  assert.deepEqual(got, [["oat", "soy"], [], undefined]);
});
