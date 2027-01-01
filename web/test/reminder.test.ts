import "./setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import type { Request } from "../src/core/transport.ts";
import { FakeServer } from "./fake-server.ts";

// "Reminders" in docs/protocol.md. A page can't, and says so. The other clients have more tests.
test("the server hears that a browser can't remind anyone", async () => {
  const headers: Request["headers"][] = [];
  const server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", '<screen title="Home"/>').on("POST /remind", "");
  const app = new HyperApp({
    home: new URL("http://shop.test/"), inputs: new Map(), catalogs: ["core/1"],
    transport: (request) => (headers.push(request.headers), server.send(request)),
  });
  await app.start();
  const perform = (xml: string) => app.perform(HyperElement.parse(xml), app.visibleScreen!);
  await perform('<button post="/remind" remind="a" remind-at="2199-01-01T00:00:00Z" remind-title="A"/>');
  assert.equal(headers.at(-1)!["Hyper-Reminder"], "unavailable");
  assert.ok(headers.every((each) => !each["Hyper-Client"]!.includes("reminders")));
  await perform('<button post="/remind" forget="a"/>');
  assert.equal(headers.at(-1)!["Hyper-Reminder"], undefined);
  assert.equal(server.requests.at(-1), "POST /remind");
});
