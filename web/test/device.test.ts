import "./setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { deviceHeaders } from "../src/core/device.ts";
import type { Request } from "../src/core/transport.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as DeviceTests.swift. The browser adds Accept-Language, and there are no copies.

test("every request says what it comes from", async () => {
  const server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", '<screen title="Home"/>');
  const sent: Request["headers"][] = [];
  const app = new HyperApp({
    home: new URL("http://shop.test/"), inputs: new Map(), catalogs: ["core/1"], version: "2.1.0", build: "45",
    transport: (request) => (sent.push(request.headers), server.send(request)),
  });
  await app.start();
  assert.equal(sent.length, 2);
  for (const headers of sent) {
    assert.equal(headers["Hyper-Client"], 'web; version="2.1.0"; build="45"');
    assert.equal(headers["Hyper-Time-Zone"], Intl.DateTimeFormat().resolvedOptions().timeZone);
  }
});

test("nothing unsafe gets into a header", () => {
  assert.equal(deviceHeaders({ version: '1"\n\\é', build: "" })["Hyper-Client"], 'web; version="1"');
});
