import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const warnings: string[] = [];

async function open(content: string, isDebug = true) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  const registry = new Registry("test/1").component("face", (node) => h("b", {}, node.string("of")));
  stop = mount(host, { registry, transport: server.send, isDebug });
  await wait(20);
}
const all = (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)];

beforeEach(() => {
  history.replaceState(null, "", "/");
  warnings.length = 0;
  console.warn = (text: string) => warnings.push(text);
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /zoe", '<screen title="Zoe"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("an item draws built-in and registered elements at its edges", async () => {
  await open('<list><item title="Zoe" detail="2 km"><leading><face of="Z"/></leading><trailing><badge>New</badge><button label="Follow" post="/f"/></trailing></item></list>');
  assert.deepEqual(all(".h-item > :not([hidden])").map((part) => part.textContent), ["Z", "Zoe", "2 km", "NewFollow"]);
  assert.deepEqual(warnings, []);
});

test("a control at the edge works by itself, and stays when the row changes", async () => {
  server.on("POST /f", '<update target="#zoe" subtitle="Followed"/>');
  await open('<list><item id="zoe" title="Zoe" get="/zoe"><trailing><button id="f" label="Follow" post="/f"/></trailing></item></list>');
  const [button] = all(".h-edge button");
  button.focus();
  button.click();
  await wait(20);
  assert.equal(all(".h-edge button")[0], button);
  assert.equal(document.activeElement, button);
  assert.equal(all(".h-behind")[0].getAttribute("aria-label"), "Zoe, Followed");
  all(".h-behind")[0].click();
  await wait(20);
  assert.equal(location.pathname, "/zoe");
});

test("an item has a row's padding only in a list", async () => {
  await open('<item title="A"/><card><item title="B" get="/zoe"/></card><list><item title="C"/><card><item title="D"/></card></list>');
  assert.deepEqual(all(".h-item.h-pad").map((item) => item.textContent), ["C"]);
});

test("a quiet item looks different, and can still be tapped", async () => {
  server.on("POST /read", '<update target="#new" tone="secondary"/>');
  await open('<list><item id="new" title="New" post="/read"/><item title="Read" tone="secondary" get="/zoe"/><item title="Odd" tone="danger"/></list>');
  const quiet = () => all(".h-quiet").map((item) => item.textContent);
  assert.deepEqual(quiet(), ["Read"]);
  all(".h-tap")[0].click();
  await wait(20);
  assert.deepEqual(quiet(), ["New", "Read"]);
  assert.equal(all(".h-spinner").length, 0);
  all(".h-tap")[1].click();
  await wait(20);
  assert.equal(location.pathname, "/zoe");
});

test("other children are ignored, with one warning in a debug build", async () => {
  const content = '<item title="Zoe"><stray/><swipe-actions/></item><item title="Bo"><stray/></item>';
  await open(content, false);
  assert.deepEqual(warnings, []);
  stop();
  await open(content);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /<item> ignores <stray>/);
});
