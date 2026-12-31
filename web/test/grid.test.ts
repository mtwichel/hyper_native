import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string, registry = new Registry()) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
}
const grid = () => host.querySelector<HTMLElement>(".h-grid")!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("a grid tells the page how wide a card is at least", async () => {
  await open("<grid><text>A</text></grid>");
  assert.equal(grid().style.getPropertyValue("--h-item"), "160px");
  stop();
  await open('<grid min-item-width="240" spacing="8"><text>A</text></grid>');
  assert.equal(grid().style.getPropertyValue("--h-item"), "240px");
  assert.equal(grid().style.gap, "8px");
});

test("the last card of a grid loads more", async () => {
  server.on("GET /more", "<response><text>C</text><text>D</text></response>");
  await open('<grid id="g"><text>A</text><card get="/more" trigger="appear" target="#g" swap="append"><text>B</text></card></grid>');
  await wait(20);
  assert.deepEqual([...grid().children].map((card) => card.textContent), ["A", "B", "C", "D"]);
});

test("an app's own grid takes its place everywhere", async () => {
  const registry = new Registry("test/1").component("grid", () => {
    const element = document.createElement("div");
    element.textContent = "Own";
    return element;
  });
  const { warn } = console;
  const warnings: unknown[] = [];
  console.warn = (...words) => warnings.push(words);
  try {
    await open("<grid/><form><grid/><list><item title='A'/></list></form><slot id='s'><grid/></slot><column><grid/></column>", registry);
  } finally {
    console.warn = warn;
  }
  assert.equal(host.textContent!.match(/Own/g)?.length, 4);
  assert.equal(grid(), null);
  assert.deepEqual(warnings, []);
});
