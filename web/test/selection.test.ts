import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as SelectionTests.swift, SelectionTest.kt and selection_test.dart.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

async function show(content: string, registry = new Registry()) {
  server.on("GET /home", `<screen>${content}</screen>`);
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
}
const pressed = () => [...host.querySelectorAll(".h-tap, .h-behind")].map((each) => each.getAttribute("aria-pressed"));

test("what is selected looks and sounds so, and an update changes it", async () => {
  await show(`<chip id="a" selected="true" icon="home" put="/x">A</chip><card id="b" selected="false" put="/x"><text>B</text></card>
    <list><item id="c" title="C" selected="true" put="/x"/><item title="D" put="/x"/></list>
    <card id="e" selected="true" put="/x"><button label="Inside" put="/x"/></card><button label="Flip" post="/flip"/>`);
  assert.deepEqual(pressed(), ["true", "false", "true", null, "true"]);
  const marks = () => [...host.querySelectorAll(".h-chip, .h-card, .h-item")]
    .map((each) => `${each.classList.contains("h-selected")} ${each.querySelectorAll(".h-mark").length}`);
  assert.deepEqual(marks(), ["true 1", "false 0", "true 1", "false 0", "true 1"]);
  server.on("POST /flip", `<response><update target="#a" selected="false"/><update target="#b" selected="true"/>
    <update target="#c" selected="false"/><update target="#e" selected="false"/></response>`);
  [...host.querySelectorAll<HTMLElement>(".h-button")].at(-1)!.click();
  await wait(20);
  assert.deepEqual(pressed(), ["false", "true", "false", null, "false"]);
  assert.deepEqual(marks(), ["false 0", "true 1", "false 0", "false 0", "false 0"]);
});

test("what is selected says so without a control too, and a component of the app's own can read it", async () => {
  let knows: boolean | undefined;
  await show('<chip selected="true">A</chip><chip selected="true" get="/a">B</chip><size selected="true"/>',
    new Registry("test/1").component("size", (node) => (knows = node.isSelected, h("p"))));
  assert.equal(knows, true);
  assert.deepEqual([...host.querySelectorAll(".h-mark")].map((each) => each.getAttribute("aria-label")), ["Selected", null]);
  assert.equal(host.querySelector("a.h-tap")!.getAttribute("aria-current"), "true");
});
