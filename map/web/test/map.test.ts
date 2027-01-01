import "../../../web/test/setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry, type Words } from "hyper-native-web";
import { FakeServer } from "../../../web/test/fake-server.ts";

// What a map shows, and what a pin does. MapTest.kt, MapTests.swift and map_test.dart have the same.

// What jsdom does not have: a size.
const observers = new Set<() => void>();
globalThis.ResizeObserver = class {
  constructor(private changed: () => void) {}
  observe() {
    observers.add(this.changed);
  }
  unobserve() {}
  disconnect() {
    observers.delete(this.changed);
  }
} as unknown as typeof ResizeObserver;
let size = { clientWidth: 0, clientHeight: 0 };
for (const name of ["clientWidth", "clientHeight"] as const) {
  Object.defineProperty(HTMLElement.prototype, name, { get: () => size[name], configurable: true });
}
Object.defineProperty(globalThis, "navigator", { value: window.navigator, configurable: true });
const { addMap } = await import("../src/index.ts");

let stop = () => {};
afterEach(() => stop());

const tiles = { url: "https://tiles.test/{z}/{x}/{y}.png", attribution: { "© Mapmakers": "https://maps.test/copyright" } };

async function open(xml: string, registry = addMap(new Registry(), tiles), words: Partial<Words> = {}) {
  const server = new FakeServer();
  server.on("GET /", '<app href="/shops"/>');
  server.on("GET /shops", `<screen title="Shops">${xml}</screen>`);
  history.replaceState(null, "", "/");
  size = { clientWidth: 0, clientHeight: 0 };
  stop = mount(document.getElementById("app")!, { registry, transport: server.send, words });
  await wait(20);
  size = { clientWidth: 360, clientHeight: 240 };
  for (const changed of observers) changed();
  return server;
}

const pins = () => [...document.querySelectorAll<HTMLButtonElement>(".h-pin button")];
const pin = (title: string) => pins().find((button) => button.getAttribute("aria-label") === title)!;
/** Where a pin points at, from the top left of the map. */
const place = (title: string) => {
  const parts = [pin(title).closest<HTMLElement>(".h-pin-place")!, document.querySelector<HTMLElement>(".leaflet-map-pane")!];
  const sum = (side: "left" | "top") => parts.reduce((sum, { style }) => sum + (parseFloat(style[side]) || 0), 0);
  return { x: sum("left"), y: sum("top") };
};

const shops = `
  <map id="shops" label="Shops near you">
    <pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" get="/shops/soho" target="#none"/>
    <slot id="more"><pin latitude="51.45" longitude="-0.2" title="Putney" selected="true"/></slot>
    <pin latitude="91" longitude="0" title="Nowhere"/>
    <pin title="Nowhere"/>
    <fallback><text>Old</text></fallback>
  </map>`;

test("shows all pins at first", async () => {
  await open(shops);
  assert.deepEqual(pins().map((button) => button.getAttribute("aria-label")), ["Soho", "Putney"]);
  for (const title of ["Soho", "Putney"]) {
    const { x, y } = place(title);
    assert.ok(x >= 0 && x <= 360 && y >= 44 && y <= 240, `${title} is at ${x}, ${y}`);
  }
  // As close as they allow, and not the whole world.
  assert.ok(Math.abs(place("Soho").y - place("Putney").y) > 60);
});

test("a screen reader can reach each pin", async () => {
  await open(shops);
  const map = document.querySelector(".h-map")!;
  assert.equal(map.getAttribute("role"), "group");
  assert.equal(map.getAttribute("aria-label"), "Shops near you");
  assert.equal(pin("Soho").localName, "button");
  assert.equal(pin("Soho").closest("[aria-hidden=true]"), null);
  assert.equal(pin("Soho").getAttribute("aria-current"), null);
  assert.equal(pin("Putney").getAttribute("aria-current"), "true");
  // It has nothing to do.
  assert.equal(pin("Soho").getAttribute("aria-disabled"), null);
  assert.equal(pin("Putney").getAttribute("aria-disabled"), "true");
});

test("a pin runs its control", async () => {
  const server = await open(shops.replace('target="#none"', 'open="sheet"'));
  server.on("GET /shops/soho", '<screen title="Soho"><text id="open">Open until 6</text></screen>');
  pin("Putney").click();
  pin("Soho").click();
  await wait(20);
  assert.equal(server.requests.at(-1), "GET /shops/soho");
  assert.match(document.body.textContent!, /Open until 6/);
});

test("an update changes the pins and not the camera", async () => {
  const server = await open(shops);
  server.on("GET /shops/soho", `<response>
    <update target="#soho" selected="true"/>
    <update target="#more" swap="inner"><pin latitude="40.7" longitude="-74" title="New York"/></update>
  </response>`);
  const before = place("Soho");
  const button = pin("Soho");
  button.click();
  await wait(20);
  assert.deepEqual(pins().map((button) => button.getAttribute("aria-label")), ["Soho", "New York"]);
  assert.equal(pin("Soho"), button);
  assert.equal(button.getAttribute("aria-current"), "true");
  assert.deepEqual(place("Soho"), before);
  assert.ok(place("New York").x < 0);
});

test("pins that come later are all shown, once", async () => {
  const server = await open('<map id="shops"/><button label="Find" get="/find" target="#none"/>');
  server.on("GET /find", '<response><update target="#shops" swap="inner"><pin latitude="51.51" longitude="-0.13" title="Soho"/></update></response>');
  [...document.querySelectorAll<HTMLElement>("[role=button], button")].find((button) => button.textContent === "Find")!.click();
  await wait(20);
  const { x, y } = place("Soho");
  assert.ok(Math.abs(x - 180) <= 1 && y > 100 && y < 160, `${x}, ${y}`);
});

test("says who made the map", async () => {
  await open(shops);
  const link = document.querySelector<HTMLAnchorElement>(".leaflet-control-attribution a")!;
  assert.equal(link.textContent, "© Mapmakers");
  assert.equal(link.href, "https://maps.test/copyright");
});

test("an app without the package shows the fallback", async () => {
  await open(shops, new Registry());
  assert.equal(document.querySelector(".h-map"), null);
  assert.match(document.body.textContent!, /Old/);
});

test("the names of a map and a pin without one are the app's", async () => {
  await open('<map id="shops"><pin latitude="51.51" longitude="-0.13"/></map>', undefined, { map: "Karte", pin: "Ort" });
  assert.equal(document.querySelector(".h-map")!.getAttribute("aria-label"), "Karte");
  assert.deepEqual(pins().map((button) => button.getAttribute("aria-label")), ["Ort"]);
});
