import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h } from "../src/ui/dom.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  const registry = new Registry("test/1").component("probe", (node) => h("p", {}, `Probe ${node.isRow}`));
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
}
const carousel = () => host.querySelector<HTMLElement>(".h-carousel")!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("a carousel holds cards of any kind, between lists too", async () => {
  await open('<list><item title="A"/></list><carousel label="Drinks"><card><text>B</text></card><probe/></carousel><list><item title="C"/></list>');
  assert.deepEqual([...carousel().children].map((card) => card.textContent), ["B", "Probe false"]);
  assert.equal(host.querySelectorAll(".h-list").length, 2);
});

test("a keyboard and a screen reader find it by its label", async () => {
  await open('<carousel label="Drinks"><text>A</text></carousel>');
  assert.equal(carousel().tabIndex, 0);
  assert.equal(carousel().getAttribute("aria-label"), "Drinks");
});

test("a swap adds cards, and the others stay", async () => {
  server.on("POST /more", '<update target="#c" swap="append"><text>B</text></update>');
  await open('<carousel id="c" item-width="200" spacing="4"><text>A</text></carousel><button label="Add" post="/more"/>');
  const [element, first] = [carousel(), carousel().firstElementChild];
  assert.equal(element.style.getPropertyValue("--h-item"), "200px");
  assert.equal(element.style.gap, "4px");
  [...host.querySelectorAll("button")].find((button) => button.textContent === "Add")!.click();
  await wait(20);
  assert.equal(carousel(), element);
  assert.equal(element.firstElementChild, first);
  assert.equal(element.textContent, "AB");
});
