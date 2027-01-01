import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { mock, test } from "node:test";
import { HyperServer, reply, type SentLocation } from "hyper-native";
import { inspector } from "hyper-native/inspector";

test("a route gets the location, and nothing keeps it", async (t) => {
  const seen: (SentLocation | undefined)[] = [];
  const log = mock.method(console, "log", () => {});
  const app = new HyperServer().use(inspector());
  app.post("/near", ({ location }) => {
    seen.push(location);
    return reply(undefined);
  });
  const server = await app.listen(0);
  t.after(() => server.close());
  t.after(() => log.mock.restore());
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  for (const header of [
    "granted; latitude=52.37; longitude=-4.90; accuracy=812", "denied", "unavailable", "granted; latitude=91; longitude=0; accuracy=1",
    "somewhere",
  ]) await fetch(`${base}/near`, { method: "POST", headers: { "Hyper-Location": header } });
  await fetch(`${base}/near`, { method: "POST" });
  assert.deepEqual(seen, [
    { permission: "granted", latitude: 52.37, longitude: -4.9, accuracy: 812 }, { permission: "denied" }, { permission: "unavailable" },
    { permission: "unavailable" }, undefined, undefined,
  ]);
  assert.doesNotMatch(JSON.stringify(log.mock.calls.map((call) => call.arguments)), /52\.37/);
  const { exchanges } = await (await fetch(`${base}/_inspect/exchanges`)).json();
  assert.equal(exchanges[0].request.headers["hyper-location"], "granted; (not kept)");
  assert.equal(exchanges[1].request.headers["hyper-location"], "denied");
  assert.doesNotMatch(JSON.stringify(exchanges.slice(0, 1)), /52\.37/);
});
