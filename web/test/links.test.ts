import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import { HyperController } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same tests as LinkTests.swift, in the same order. Those with a page around them are in sign-in.test.ts.

const tabs = '<tab id="menu" title="Menu" href="/menu"/><tab id="orders" title="Orders" href="/orders"/>';
let server: FakeServer;
let app: HyperApp;

const newApp = () =>
  new HyperApp({ home: new URL("http://shop.test/"), transport: server.send, inputs: new Map(), catalogs: ["core/1"] });

beforeEach(() => {
  server = new FakeServer()
    .on("GET /", `<app>${tabs}</app>`)
    .on("GET /menu", '<screen title="Menu"/>')
    .on("GET /orders", '<screen title="Orders"/>')
    .on("GET /orders/7", '<screen title="Order 7"/>')
    .on("GET /receipts/7?a=b", '<screen title="Receipt" tab="orders"/>')
    .on("GET /bag", '<screen title="Bag"/>')
    .on("GET /sign-in", '<screen title="Sign in"/>')
    .on("GET /sign-up", '<screen title="Sign up"/>');
  app = newApp();
});

/** The selected tab, and what is on its stack and sheets. */
const place = () => [app.selectedTab, ...app.baseLayer!.stack.flatMap((layer) => layer.screens).map((screen) => screen.title)];
const title = () => app.visibleScreen!.title;
const perform = (xml: string) => app.perform(HyperElement.parse(xml), app.visibleScreen!);

/** The server forgets who is signed in, and gives a way back in. */
function signOut() {
  for (const path of ["/", "/menu", "/orders", "/orders/7"]) server.on(`GET ${path}`, '<app href="/sign-in"/>', { status: 401 });
}
async function signIn(start = "") {
  server
    .on("GET /menu", '<screen title="Menu"/>')
    .on("GET /orders/7", '<screen title="Order 7"/>')
    .on("POST /sign-in", `<app${start}>${tabs}</app>`);
  await perform('<button post="/sign-in"/>');
}

test("a link opens a screen before the app has loaded", async () => {
  const controller = new HyperController();
  controller.open("http://shop.test/orders/7#top");
  controller.attach(app);
  await app.start();
  assert.deepEqual(place(), ["orders", "Orders", "Order 7"]);
  controller.open("/sign-up");
  await wait(5);
  assert.equal(title(), "Sign up");
});

test("a link opens a screen in a running app", async () => {
  await app.start();
  await perform('<button get="/bag" open="sheet"/>');
  assert.ok(await app.openLink("http://SHOP.test:80/orders/7"));
  assert.equal(app.selectedTab, "orders");
  assert.equal(title(), "Order 7");
  await app.select("menu");
  assert.deepEqual(place(), ["menu", "Menu", "Bag"]);
  await app.openLink("/sign-up");
  assert.deepEqual(place(), ["menu", "Menu", "Bag", "Sign up"]);
  await app.openLink("/menu");
  assert.deepEqual(place(), ["menu", "Menu"]);
  await app.openLink("http://shop.test");
  assert.deepEqual(place(), ["menu", "Menu"]);
});

test("a screen that is already open is fetched again", async () => {
  await app.start();
  await app.openLink("/orders/7");
  server.on("GET /orders/7", '<screen title="Order 7, ready"/>');
  await app.openLink("/orders/7");
  assert.deepEqual(app.tabs[1].layer.path.map((screen) => screen.title), ["Order 7, ready"]);
});

test("other servers are refused", async () => {
  await app.start();
  const before = [...server.requests];
  for (const link of [
    "https://shop.test/menu", "http://shop.test:8080/orders/7", "http://shop.test@evil.test/orders/7",
    "http://user@shop.test/orders/7", "http://user:word@shop.test/orders/7", "http://shop.test.evil.test/orders/7",
    "http://evilshop.test/orders/7", "http://www.shop.test/orders/7", "//evil.test/orders/7", "\\\\evil.test/orders/7",
    "shop://shop.test/orders/7", "javascript:alert(1)", "file:///orders/7", "mailto:a@shop.test",
  ]) assert.equal(await app.openLink(link), false, link);
  assert.deepEqual(server.requests, before);
  assert.deepEqual(place(), ["menu", "Menu"]);
});

test("a link waits until the user has signed in", async () => {
  signOut();
  await app.openLink("/orders/7");
  await app.start();
  assert.deepEqual(place(), ["", "Sign in"]);
  const saved = app.save();
  app = newApp();
  await app.start({ restoring: saved });
  assert.deepEqual(place(), ["", "Sign in"]);
  await signIn(' start="/sign-up"');
  assert.equal(title(), "Order 7");
});

test("a link waits in a running app too", async () => {
  await app.start();
  signOut();
  await app.openLink("/orders/7");
  assert.deepEqual(place(), ["", "Sign in"]);
  await signIn();
  assert.equal(title(), "Order 7");
  // Only once.
  await signIn();
  assert.deepEqual(place(), ["menu", "Menu"]);
});

test("an address that leads nowhere does not come back", async () => {
  await app.start();
  await app.openLink("/nothing");
  await signIn();
  assert.deepEqual(place(), ["menu", "Menu"]);
});
