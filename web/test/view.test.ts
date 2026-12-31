import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Registry, type MountOptions, type Node } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// What hyper_view_test.dart and its siblings check on the other platforms, and what a browser adds.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(path = "/", options: Partial<MountOptions> = {}) {
  history.replaceState(null, "", path);
  await reopen(options);
}
async function reopen(options: Partial<MountOptions> = {}) {
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true, ...options });
  await wait(20);
}

const isVisible = (element: Element) => !element.closest("[hidden], [inert]");
const all = (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)].filter(isVisible);
const labelled = (label: string) =>
  all("button, a, [role=button]").findLast((each) => (each.textContent ?? "").includes(label)) ?? assert.fail(`Nothing says ${label}`);
async function click(label: string) {
  labelled(label).click();
  await wait(20);
}
async function back() {
  history.back();
  await wait(30);
}
const title = () => all("h1").at(-1)?.textContent;
const text = () => all(".h-screen").at(-1)?.textContent ?? "";
const page = (path: string, xml: string, headers = {}) => server.on(`GET ${path}`, xml, headers);

beforeEach(() => {
  server = new FakeServer();
  page("/", '<app><tab id="menu" title="Menu" icon="home" href="/menu"/><tab id="orders" title="Orders" icon="receipt" href="/orders" badge="1"/></app>');
  page("/menu", '<screen title="Menu"><toolbar><button icon="bag" label="Bag" badge="2" get="/bag" open="sheet"/></toolbar><list><item title="Latte" get="/latte"/></list></screen>', { "cache-groups": '"menu"' });
  page("/latte", '<screen title="Latte"><button label="Buy" get="/bag" open="sheet"/></screen>');
  page("/bag", '<screen title="Your bag"><form id="f" post="/orders"><list><text-field name="name" label="Name"/></list></form><button label="Order" submit="f"/><item title="Milk" get="/milk"/></screen>');
  page("/milk", '<screen title="Milk"/>');
  page("/orders", '<screen title="Orders"/>');
  page("/orders/7", '<screen title="Order 7"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("unknown components show a placeholder, or their fallback", async () => {
  page("/menu", '<screen title="Menu"><nope/><nope><fallback><text>Instead</text></fallback></nope></screen>');
  await open();
  assert.match(text(), /Unknown component <nope>.*Instead/);
  stop();
  await open("/", { isDebug: false });
  assert.doesNotMatch(text(), /Unknown/);
});

test("one tab has no bar", async () => {
  page("/", '<app><tab id="menu" title="Menu" href="/menu"/></app>');
  await open();
  assert.equal(all(".h-tabs").length, 0);
  assert.equal(title(), "Menu");
});

test("the browser's back button pops in the sheet, then closes it, then pops, then changes tab", async () => {
  await open("/orders");
  await click("Menu");
  await click("Latte");
  await click("Buy");
  await click("Milk");
  const seen = [title()];
  for (let i = 0; i < 4; i++) {
    await back();
    seen.push(title());
  }
  assert.deepEqual(seen, ["Milk", "Your bag", "Latte", "Menu", "Orders"]);
  history.forward();
  await wait(30);
  assert.equal(title(), "Menu");
});

test("the app's own back button goes back in the browser's history", async () => {
  await open();
  await click("Latte");
  const { length } = history;
  assert.equal(location.pathname, "/latte");
  await click("Back");
  assert.equal(location.pathname, "/menu");
  await click("Latte");
  assert.equal(history.length, length);
});

test("a form that was sent does not come back", async () => {
  server.on("POST /orders", "", { status: 204, "nav-close": "sheet", "nav-tab": "orders", "nav-open": "push /orders/7" });
  await open();
  await click("Bag");
  await click("Order");
  assert.equal(location.pathname, "/orders/7");
  assert.equal(host.querySelectorAll("dialog").length, 0);
  await back();
  assert.equal(title(), "Menu");
});

test("Escape closes a sheet", async () => {
  await open();
  await click("Bag");
  host.querySelector("dialog")!.dispatchEvent(new Event("cancel", { cancelable: true }));
  await wait(20);
  assert.equal(title(), "Menu");
  assert.equal(location.pathname, "/menu");
});

test("a screen reader says what an icon does, and its badge", async () => {
  await open();
  const bag = labelled("Bag");
  assert.equal(bag.textContent, "Bag2");
  assert.equal(bag.querySelector("svg")!.getAttribute("aria-hidden"), "true");
});

test("a menu item asks first, and then the server closes the screen", async () => {
  page("/latte", '<screen title="Latte"><toolbar><menu label="More"><button label="Delete" delete="/latte" confirm="Really?"/></menu></toolbar></screen>');
  server.on("DELETE /latte", "", { status: 204, "nav-close": "screen" });
  await open();
  await click("Latte");
  await click("More");
  await click("Delete");
  assert.match(all("dialog").at(-1)!.textContent!, /Really\?/);
  assert.ok(!server.requests.includes("DELETE /latte"));
  await click("Delete");
  assert.ok(server.requests.includes("DELETE /latte"));
  assert.equal(title(), "Menu");
});

test("an error without markup shows a message", async () => {
  page("/latte", '<screen title="Latte"><button label="Fail" post="/fail"/></screen>');
  await open();
  await click("Latte");
  await click("Fail");
  assert.match(all("[role=alert]").at(-1)!.textContent!, /Something went wrong/);
});

test("a reload returns to the same place", async () => {
  await open();
  await click("Latte");
  await click("Buy");
  const input = all("input")[0] as HTMLInputElement;
  input.value = "Zoë";
  input.dispatchEvent(new Event("input"));
  await click("Milk");
  dispatchEvent(new Event("pagehide"));
  stop();
  await reopen();
  assert.equal(title(), "Milk");
  await back();
  assert.equal((all("input")[0] as HTMLInputElement).value, "Zoë");
  await back();
  assert.equal(title(), "Latte");
});

test("a screen that can't be refreshed says so", async () => {
  page("/latte", '<screen title="Latte"><button label="Like" post="/like"/></screen>', { "cache-groups": '"menu"' });
  server.on("POST /like", "", { status: 204, "cache-group-invalidation": '"menu"' });
  await open();
  await click("Latte");
  server.during.set("POST /like", async () => (server.isDown = true));
  await click("Like");
  assert.match(all(".h-notice")[0].textContent!, /Can't reach the server/);
  server.isDown = false;
  await click("Back");
  assert.equal(all(".h-notice").length, 0);
});

// The page itself

test("an update keeps HTML elements, focus and what was typed", async () => {
  page("/menu", '<screen title="Menu"><list id="l"><item id="a" title="A"/><text-field id="t" name="t" label="T"/></list><button label="Add" post="/add"/></screen>');
  server.on("POST /add", '<response><update target="#l" swap="prepend"><item id="b" title="B"/></update><update target="#t" label="Changed"/></response>');
  await open();
  const input = all("input")[0] as HTMLInputElement;
  input.focus();
  input.value = "typed";
  input.dispatchEvent(new Event("input"));
  labelled("Add").click();
  await wait(20);
  assert.equal(all("input")[0], input);
  assert.equal(document.activeElement, input);
  assert.equal(input.value, "typed");
  assert.deepEqual(all(".h-row").map((row) => row.textContent), ["B", "A", "Changed"]);
});

test("the Enter key submits the form around a field", async () => {
  server.on("POST /orders", "", { status: 204 });
  await open("/bag");
  const input = all("input")[0] as HTMLInputElement;
  input.value = "Zoe";
  input.dispatchEvent(new Event("input"));
  input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter" }));
  await wait(20);
  assert.equal(server.requests.at(-1), "POST /orders name=Zoe");
});

test("what leads to a screen is a link, and what changes something is not", async () => {
  page("/menu", '<screen title="Menu"><item title="Go" get="latte"/><item title="Do" post="/x"/><item title="Evil" get="https://evil.test/"/><item title="Script" get="javascript:alert(1)" open="browser"/></screen>');
  await open();
  assert.equal((labelled("Go") as HTMLAnchorElement).href, "http://shop.test/latte");
  assert.equal(labelled("Do").localName, "div");
  assert.ok(all("a").every((link) => /^http:\/\/shop\.test\//.test((link as HTMLAnchorElement).href)));
  const event = new MouseEvent("click", { metaKey: true, bubbles: true, cancelable: true });
  labelled("Go").addEventListener("click", (click) => {
    assert.ok(!click.defaultPrevented);
    click.preventDefault();
  });
  labelled("Go").dispatchEvent(event);
  await wait(20);
  assert.equal(title(), "Menu");
});

test("a component of the app's own is updated in place, and told when it goes", async () => {
  const log: string[] = [];
  const registry = new Registry("test/1").component("counter", (node: Node) => {
    log.push("drawn");
    const element = h("div", {}, node.string("n"));
    return {
      element,
      update: () => (element.textContent = node.string("n") ?? ""),
      remove: () => log.push("removed"),
    };
  }).component("plain", (node) => h("b", {}, node.text));
  page("/menu", '<screen title="Menu"><counter id="c" n="1" get="/latte"/><plain id="p">old</plain><button label="Add" post="/add"/><button label="Drop" post="/drop"/></screen>');
  server.on("POST /add", '<response><update target="#c" n="2"/><update target="#p"><plain id="p">new</plain></update></response>');
  server.on("POST /drop", '<update target="#c" swap="delete"/>');
  await open("/", { registry });
  const link = labelled("1");
  await click("Add");
  assert.equal(labelled("2"), link);
  assert.equal(all("b")[0].textContent, "new");
  await click("2");
  assert.equal(title(), "Latte");
  await back();
  await click("Drop");
  assert.deepEqual(log, ["drawn", "removed"]);
});

test("markup in text is only text", async () => {
  page("/menu", '<screen title="&lt;img src=x&gt;"><text>&lt;script&gt;alert(1)&lt;/script&gt;</text></screen>');
  await open();
  assert.equal(host.querySelectorAll("script, img").length, 0);
  assert.match(text(), /<script>/);
});

test("every built-in component is there", async () => {
  const names = "column row list section slot spacer divider text icon image item badge progress empty button menu form text-field text-area date-field toggle picker multi-picker stepper";
  const registry = new Registry();
  for (const name of names.split(" ")) assert.ok(registry.lookUp(name), name);
});

test("the app fits above the on-screen keyboard", async () => {
  const viewport = Object.assign(new window.EventTarget(), { height: innerHeight, offsetTop: 0, scale: 1 });
  Object.assign(window, { visualViewport: viewport });
  window.HTMLElement.prototype.scrollIntoView = () => {};
  Object.defineProperty(document.documentElement, "clientHeight", { value: innerHeight, configurable: true });
  const change = (values: Partial<typeof viewport>) => {
    Object.assign(viewport, values);
    viewport.dispatchEvent(new window.Event("resize"));
  };
  try {
    await open();
    const root = host.querySelector<HTMLElement>(".h-app")!;
    const isFitted = () => root.classList.contains("h-keyboard");
    change({ height: innerHeight - 300, offsetTop: 40 });
    assert.ok(isFitted());
    assert.equal(root.style.getPropertyValue("--h-view-height"), `${innerHeight - 300}px`);
    assert.equal(root.style.getPropertyValue("--h-view-top"), "40px");
    // Zooming in is not a keyboard.
    change({ scale: 2 });
    assert.ok(!isFitted());
    change({ height: innerHeight, scale: 1 });
    assert.ok(!isFitted());
  } finally {
    Object.assign(window, { visualViewport: undefined });
  }
});

test("the room for the camera is left only once", async () => {
  const setWidth = (value: number) => {
    Object.defineProperty(document.documentElement, "clientWidth", { value, configurable: true });
    window.dispatchEvent(new window.Event("resize"));
  };
  Object.defineProperty(window, "screen", { value: { width: 924, height: 412 }, configurable: true });
  await open();
  const isClear = () => host.querySelector(".h-app")!.classList.contains("h-clear");
  setWidth(869);
  assert.ok(isClear());
  setWidth(924);
  assert.ok(!isClear());
});

test("a screen can hide its bar, or lay it on a picture", async () => {
  page("/latte", '<screen title="Latte" bar="overlay"><image src="/a.jpg"/><text>Milk</text></screen>');
  page("/milk", '<screen title="Milk" bar="hidden"><text>Oat</text></screen>');
  await open("/latte");
  const screen = () => all(".h-screen").at(-1)!;
  assert.ok(screen().classList.contains("h-under-bar"));
  assert.ok(!screen().classList.contains("h-no-bar"));
  stop();
  await open("/milk");
  assert.ok(screen().classList.contains("h-no-bar"));
  assert.ok(!screen().classList.contains("h-under-bar"));
  assert.equal(title(), "Milk");
});

test("a main action stays with the tabs, and submits a form", async () => {
  page("/menu", `<screen title="Menu"><toolbar><button placement="floating" label="Scan" get="/scan" disabled="true"/>
    <button placement="pinned" label="Order" badge="3" submit="f"/></toolbar><form id="f" post="/orders"><text-field name="note" value="Hot"/></form></screen>`);
  await open("/menu");
  assert.equal(all(".h-pinned .h-button").length, 1);
  assert.equal(all(".h-pinned .h-count")[0]?.textContent, "3");
  assert.ok((all(".h-floating .h-button")[0] as HTMLButtonElement).disabled);
  assert.equal(all(".h-tabs").length, 1);
  assert.equal(all(".h-bottom").length, 0);
  await click("Order");
  assert.ok(server.requests.some((request) => request.startsWith("POST /orders")));
});
