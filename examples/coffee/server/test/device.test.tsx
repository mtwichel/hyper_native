import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { HyperServer, parseDevice, reply, type Device } from "hyper-native";

test("handlers and auth get the device", async (t) => {
  let seen: Device | undefined;
  const app = new HyperServer<string>({
    auth: { user: ({ device }) => ((seen = device), "someone"), signedOut: () => <app href="/sign-in" /> },
    onError: (_, { device }) => reply(<screen title={device.timeZone} />, { status: 503 }),
  });
  app.get("/broken", () => {
    throw new Error("Broken on purpose");
  });
  app.get("/", ({ device }) => <screen title={JSON.stringify(device)} />);
  const server = await app.listen(0);
  t.after(() => server.close());
  const headers = {
    "Hyper-Client": 'ios; version="2.1.0"; build="45"', "Hyper-Time-Zone": "Europe/Paris",
    "Accept-Language": "fr-CA, en-GB;q=0.9",
  };
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const response = await fetch(`${base}/`, { headers });
  const device = { platform: "ios", version: "2.1.0", build: "45", timeZone: "Europe/Paris", languages: ["fr-CA", "en-GB"], canPush: false, canRemind: false, pushToken: undefined };
  assert.deepEqual(seen, device);
  assert.ok((await response.text()).includes("Europe/Paris"));
  assert.ok((await (await fetch(`${base}/broken`, { headers })).text()).includes("Europe/Paris"));
});

test("what is missing or makes no sense is undefined", () => {
  const nothing = { platform: undefined, version: undefined, build: undefined, timeZone: undefined, languages: undefined, canPush: false, canRemind: false, pushToken: undefined };
  assert.deepEqual(parseDevice({}), nothing);
  assert.deepEqual(
    parseDevice({ "hyper-client": '"; version=2; build=""', "hyper-time-zone": "Mars/Base", "accept-language": "*, x_y, ;q=1, en;q=0" }),
    nothing,
  );
  assert.deepEqual(parseDevice({ "hyper-client": "web" }), { ...nothing, platform: "web" });
  // An older app.
  assert.deepEqual(parseDevice({ "hyper-platform": "android" }), { ...nothing, platform: "android" });
  // The best language comes first, wherever it is in the header.
  assert.deepEqual(parseDevice({ "accept-language": "en;q=0.5, *;q=0.1, de" }).languages, ["de", "en"]);
});

test("an app says whether it can show notifications, and what it registered", async (t) => {
  assert.equal(parseDevice({ "hyper-client": 'ios; version="1"; push' }).canPush, true);
  assert.equal(parseDevice({ "hyper-client": 'ios; version="1; push"' }).canPush, false);
  assert.equal(parseDevice({ "hyper-client": 'ios; version="1"; push; reminders' }).canRemind, true);
  assert.equal(parseDevice({ "hyper-client": 'ios; version="1"; push; reminders' }).canPush, true);
  assert.equal(parseDevice({ "hyper-client": 'ios; version="1; reminders"; push' }).canRemind, false);
  assert.equal(parseDevice({ "hyper-push-token": "abc" }).pushToken, "abc");
  const app = new HyperServer();
  app.post("/orders", () => reply(undefined, { ask: "push" }));
  const server = await app.listen(0);
  t.after(() => server.close());
  const response = await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}/orders`, { method: "POST" });
  assert.equal(response.headers.get("hyper-ask"), "push");
});
