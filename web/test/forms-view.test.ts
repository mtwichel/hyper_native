import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// What a user sees of forms. Their rules are in forms.test.ts.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => void (server = new FakeServer().on("GET /", '<app href="/home"/>')));
afterEach(() => {
  stop();
  sessionStorage.clear();
});

async function open(screen: string) {
  server.on("GET /home", screen);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}

test("a hidden value takes no space", async () => {
  await open('<screen><form><list><hidden name="id" value="7"/><text-field name="name" label="Name"/></list></form></screen>');
  assert.equal(host.querySelectorAll("li").length, 1);
  assert.equal(host.querySelectorAll(".h-group").length, 1);
});
