import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { HyperServer, reply } from "hyper-native";

test("a route hears whether the device may remind the user", async (t) => {
  const seen: (string | undefined)[] = [];
  const app = new HyperServer();
  app.post("/remind", ({ reminder }) => {
    seen.push(reminder);
    return reply(undefined);
  });
  const server = await app.listen(0);
  t.after(() => server.close());
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/remind`;
  for (const header of ["granted", "denied", "unavailable", "maybe"]) await fetch(url, { method: "POST", headers: { "Hyper-Reminder": header } });
  await fetch(url, { method: "POST" });
  assert.deepEqual(seen, ["granted", "denied", "unavailable", undefined, undefined]);
});
