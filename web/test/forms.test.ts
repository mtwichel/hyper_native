import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as FormTests.swift, FormTest.kt and forms_test.dart.

let server: FakeServer;
let app: HyperApp;

beforeEach(() => void (server = new FakeServer()));
afterEach(() => app.stop());

/** An app with one screen. */
async function start(screen: string, restoring?: string) {
  server.on("GET /", '<app href="/form"/>').on("GET /form", screen);
  app = new HyperApp({
    home: new URL("http://shop.test/"), transport: (request) => server.send(request),
    inputs: new Registry().inputs, catalogs: ["core/1"], isDebug: true,
  });
  await app.start({ restoring });
}

const visible = () => app.visibleScreen!;
const find = (id: string) => visible().content!.first((each) => each.id === id) ?? assert.fail(`No ${id}`);
const named = (name: string) => visible().content!.first((each) => each.get("name") === name) ?? assert.fail(`No ${name}`);
const tap = (id: string) => app.tap(find(id), visible());

test("a hidden value is sent, and an update can change it", async () => {
  await start('<screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list><button id="save" submit=""/></form></screen>');
  server.on("POST /save", '<update target="#version" value="8"/>');
  await tap("save");
  await tap("save");
  assert.deepEqual(server.requests.slice(2), ["POST /save version=7&name=", "POST /save version=8&name="]);
  assert.doesNotMatch(app.save()!, /version/);
});
