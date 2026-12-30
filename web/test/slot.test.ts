import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string) {
  server.on("GET /home", `<screen title="Home">${content}<button label="Fill" post="/fill"/><button label="Empty" post="/empty"/></screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
async function click(label: string) {
  [...host.querySelectorAll("button")].find((button) => button.textContent === label)!.click();
  await wait(20);
}
const rows = () => [...host.querySelectorAll(".h-row")].map((row) => row.textContent);

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>')
    .on("POST /fill", '<update target="#s" swap="inner"><item title="One"/><item title="Two"/></update>')
    .on("POST /empty", '<update target="#s" swap="inner"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("what is in a slot in a list are rows of it, and the others stay", async () => {
  await open('<list><section><item title="A"/><slot id="s"/><item title="B"/></section></list>');
  assert.deepEqual(rows(), ["A", "B"]);
  const last = [...host.querySelectorAll(".h-row")].at(-1);
  await click("Fill");
  assert.deepEqual(rows(), ["A", "One", "Two", "B"]);
  assert.equal([...host.querySelectorAll(".h-row")].at(-1), last);
  await click("Empty");
  assert.deepEqual(rows(), ["A", "B"]);
});

test("an empty slot leaves no group and no element", async () => {
  await open('<list><section header="A"><item title="A"/></section><section><slot id="s"/></section></list>');
  assert.equal(host.querySelectorAll(".h-group").length, 1);
  await click("Fill");
  assert.equal(host.querySelectorAll(".h-group").length, 2);
  await click("Empty");
  assert.equal(host.querySelectorAll(".h-group").length, 1);
});

test("a slot outside a list adds nothing to the page", async () => {
  await open('<slot id="s"/>');
  const count = host.querySelector(".h-body")!.children.length;
  assert.equal(count, 2);
  await click("Fill");
  assert.equal(host.querySelector(".h-body")!.children.length, 4);
});
