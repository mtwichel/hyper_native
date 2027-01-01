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

/** Holds the next answer to a request back until it is let go. */
function hold(request: string) {
  let letGo = () => {};
  const held = new Promise<void>((resolve) => (letGo = resolve));
  server.during.set(request, () => held);
  return async () => (letGo(), await wait(20));
}
const sizes = `<chip id="a" put="/size/a" select="true" group="size" selected="true">A</chip>
      <chip id="b" put="/size/b" select="true" group="size">B</chip><chip id="c" put="/size/c" select="true" group="size">C</chip>
      <chip id="d" put="/size/d" select="true">D</chip><chip id="n" put="/size/n" selected="false">N</chip>
      <chip id="f" get="/list/f" target="#list" select="true" group="list">F</chip>
      <chip id="g" get="/list/g" target="#list" select="true" group="list">G</chip><text id="list">All</text>`;
/** Those that look selected. */
const selected = () => [...host.querySelectorAll(".h-chip.h-selected")].map((each) => each.textContent).join("");
const press = async (label: string) => {
  const chip = [...host.querySelectorAll<HTMLElement>(".h-chip")].find((each) => each.textContent === label)!;
  chip.closest<HTMLElement>(".h-tap")!.click();
  await wait(1);
};

test("a control that selects itself does so at the tap, and the last one of its group no longer is", async () => {
  for (const each of ["b", "d", "n"]) server.on(`PUT /size/${each}`, "", { status: 204 });
  await show(sizes);
  const letGo = ["b", "d", "n"].map((each) => hold(`PUT /size/${each}`));
  await press("B");
  assert.equal(selected(), "B");
  await press("D");
  await press("N");
  assert.equal(selected(), "BD");
  for (const each of letGo) await each();
  assert.equal(selected(), "BD");
  await press("D");
  assert.equal(selected(), "B");
});

test("a failure brings back what was selected, and says so", async () => {
  server.on("PUT /size/b", "", { status: 500 });
  await show(sizes);
  const letGo = hold("PUT /size/b");
  await press("B");
  assert.equal(selected(), "B");
  await letGo();
  assert.equal(selected(), "A");
  assert.match(host.textContent!, /Something went wrong/);
});

test("what the server answers wins", async () => {
  server.on("PUT /size/b", '<response><update target="#b" selected="false"/><update target="#c" selected="true"/></response>');
  await show(sizes);
  await press("B");
  await wait(20);
  assert.equal(selected(), "C");
});

test("the last of several quick taps counts, for the server too", async () => {
  server.on("PUT /size/b", '<response><update target="#a" selected="false"/><update target="#b" selected="true"/></response>')
    .on("PUT /size/c", "", { status: 204 });
  await show(sizes);
  const [first, last] = [hold("PUT /size/b"), hold("PUT /size/c")];
  await press("B");
  await press("C");
  assert.equal(selected(), "C");
  assert.deepEqual(server.requests.slice(2), ["PUT /size/b"]);
  await first();
  assert.equal(selected(), "C");
  assert.deepEqual(server.requests.slice(2), ["PUT /size/b", "PUT /size/c"]);
  await last();
  assert.equal(selected(), "C");
});

test("when the last of several quick taps fails, the one before stays", async () => {
  server.on("PUT /size/b", "", { status: 204 }).on("PUT /size/c", "", { status: 500 });
  await show(sizes);
  await press("B");
  await press("C");
  await wait(20);
  assert.equal(selected(), "B");
  assert.match(host.textContent!, /Something went wrong/);
});

test("a failure before the last of several quick taps does not matter", async () => {
  server.on("PUT /size/b", "", { status: 204 }).on("PUT /size/c", "", { status: 500 });
  await show(sizes);
  const letGo = hold("PUT /size/c");
  await press("C");
  await press("B");
  await letGo();
  assert.equal(selected(), "B");
  assert.doesNotMatch(host.textContent!, /Something went wrong/);
});

test("an answer that comes after that of a later tap is ignored", async () => {
  server.on("GET /list/f", '<text id="list">Only F</text>').on("GET /list/g", '<text id="list">Only G</text>');
  await show(sizes);
  const letGo = hold("GET /list/f");
  await press("F");
  await press("G");
  await wait(20);
  assert.equal(selected(), "AG");
  assert.match(host.textContent!, /Only G/);
  await letGo();
  assert.equal(selected(), "AG");
  assert.match(host.textContent!, /Only G/);
});
