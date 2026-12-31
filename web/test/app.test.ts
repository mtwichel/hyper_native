import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp, type BearerToken } from "../src/core/app.ts";
import { HyperElement, parseTarget, swapStyles } from "../src/core/element.ts";
import type { Screen } from "../src/core/navigation.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as HyperAppTests.swift, HyperAppTest.kt and hyper_app_test.dart, in the same
// order. Those that only the web needs are at the end.

let server: FakeServer;
let app: HyperApp;

const newApp = (token?: BearerToken) =>
  new HyperApp({
    home: new URL("http://shop.test/"),
    transport: (request) => server.send(request),
    inputs: new Map([["text-field", () => ""], ["toggle", () => "false"], ["search", () => ""]]),
    catalogs: ["core/1"],
    isDebug: true,
    token,
  });

/** What happens when the page goes away and the user returns. */
async function restart() {
  const saved = app.save();
  server.requests.length = 0;
  app = newApp();
  await app.start({ restoring: saved });
}

beforeEach(async () => {
  server = new FakeServer()
    .on("GET /", `
      <app>
        <tab id="menu" title="Menu" icon="cup" href="/menu"/>
        <tab id="orders" title="Orders" icon="receipt" href="/orders"/>
      </app>`)
    .on("GET /menu", `
      <screen title="Menu">
        <toolbar><button id="bag" get="/bag" open="sheet"/></toolbar>
        <item id="latte" get="/latte" open="push" loading-title="Latte"/>
      </screen>`, { "cache-groups": '"menu"' })
    .on("GET /latte", `
      <screen title="Caffè latte">
        <button id="bag" get="/bag" open="sheet"/>
        <button id="heart" post="/latte/heart" target="this"/>
      </screen>`)
    .on("GET /bag", `
      <screen title="Bag">
        <form id="checkout" post="/orders"><text-field name="name" value=""/></form>
        <button id="done" submit="checkout"/>
        <item id="milk" get="/milk" open="push"/>
      </screen>`)
    .on("GET /milk", '<screen title="Milk"/>')
    .on("GET /orders", '<screen title="Orders"/>', { "cache-groups": '"orders"' })
    .on("GET /orders/7", '<screen title="Order 7"/>');
  app = newApp();
  await app.start();
});

const visible = () => app.visibleScreen!;
const find = (screen: Screen, id: string) => screen.content!.first((each) => each.id === id)!;
const named = (name: string, screen = visible()) => screen.content!.first((each) => each.get("name") === name)!;
const tap = (id: string) => app.tap(find(visible(), id), visible());
const titles = () => app.tabs[0].layer.stack.flatMap((layer) => layer.screens).map((screen) => screen.title);
const count = (request: string) => server.requests.filter((each) => each === request).length;

test("only the visible tab loads", async () => {
  assert.deepEqual(server.requests, ["GET /", "GET /menu"]);
  await app.select("orders");
  assert.equal(server.requests.at(-1), "GET /orders");
});

test("only the first of two tabs with one id is shown", async () => {
  server.on("GET /", `
    <app>
      <tab id="menu" title="Menu" href="/menu"/>
      <tab id="menu" title="Again" href="/orders"/>
      <tab id="orders" title="Orders" href="/orders"/>
    </app>`);
  app = newApp();
  await app.start();
  assert.deepEqual(app.tabs.map((tab) => tab.id), ["menu", "orders"]);
  assert.equal(app.tabs[0].element.get("title"), "Menu");
  assert.equal(visible().title, "Menu");
});

test("push, and sheet, and push inside the sheet", async () => {
  await tap("latte");
  await tap("bag");
  await tap("milk");
  assert.deepEqual(titles(), ["Menu", "Caffè latte", "Bag", "Milk"]);
  assert.equal(app.tabs[0].layer.path.length, 1);
  assert.equal(app.tabs[0].layer.presented?.path.length, 1);
});

test("one response closes the sheet, switches tab and pushes", async () => {
  server.on("POST /orders", `
    <response>
      <update target="#bag" badge=""/>
      <response><update target="#tab-orders" badge="1"/></response>
    </response>`, { "nav-close": "sheet", "nav-tab": "orders", "nav-open": "push /orders/7" });
  await tap("bag");
  app.enter("Zoë & co", named("name"), visible());
  await tap("done");
  assert.ok(server.requests.includes("POST /orders name=Zo%C3%AB+%26+co"));
  assert.deepEqual(titles(), ["Menu"]);
  assert.equal(app.selectedTab, "orders");
  assert.equal(visible().title, "Order 7");
  assert.equal(app.tabs[1].element.get("badge"), "1");
});

test("updates reach every live screen", async () => {
  server.on("POST /latte/heart", '<response><button id="heart"/><update target="#bag" badge="2"/></response>');
  await tap("latte");
  await tap("heart");
  const { screens } = app.tabs[0].layer;
  assert.deepEqual(screens.map((screen) => find(screen, "bag").get("badge")), ["2", "2"]);
  assert.equal(find(screens[1], "heart").request, undefined);
});

test("a stale screen reloads when the user returns to it", async () => {
  server.on("POST /latte/heart", "", { status: 204, "cache-group-invalidation": '"menu", "x"' });
  await tap("latte");
  await tap("heart");
  assert.equal(count("GET /menu"), 1);
  await app.setPath([], app.tabs[0].layer);
  assert.equal(count("GET /menu"), 2);
});

/** A change to the orders, made on the menu. */
const changeOrders = () => app.perform(HyperElement.parse('<button post="/x"/>'), app.tabs[0].layer.root);

test("a change counts for a screen that was still loading", async () => {
  server.on("POST /x", "", { status: 204, "cache-group-invalidation": '"orders"' });
  server.during.set("GET /orders", async () => {
    await app.select("menu");
    await changeOrders();
  });
  await app.select("orders");
  assert.deepEqual(server.requests, ["GET /", "GET /menu", "GET /orders", "POST /x"]);
  await app.select("orders");
  await app.select("orders");
  assert.equal(count("GET /orders"), 2);
});

test("a visible screen loads again if it changed on the way", async () => {
  server.on("POST /x", "", { status: 204, "cache-group-invalidation": '"orders"' });
  server.during.set("GET /orders", changeOrders);
  await app.select("orders");
  assert.deepEqual(server.requests, ["GET /", "GET /menu", "GET /orders", "POST /x", "GET /orders"]);
});

test("coming back after a while reloads what the user sees", async () => {
  await tap("latte");
  await app.comeBack(59_000);
  assert.deepEqual(server.requests, ["GET /", "GET /menu", "GET /latte"]);
  await app.comeBack(60_000);
  assert.deepEqual(server.requests, ["GET /", "GET /menu", "GET /latte", "GET /latte"]);
  await app.setPath([], app.tabs[0].layer);
  await app.setPath([], app.tabs[0].layer);
  assert.deepEqual(server.requests, ["GET /", "GET /menu", "GET /latte", "GET /latte", "GET /menu"]);
});

test("a failed form shows the server's markup in place", async () => {
  server.on("POST /orders", '<screen title="Fix it"><text-field name="name" value="echo"/></screen>', { status: 422 });
  await tap("bag");
  const sheet = visible();
  app.enter("typed", named("name"), sheet);
  await tap("done");
  assert.equal(visible(), sheet);
  assert.equal(sheet.title, "Fix it");
  assert.equal(app.value(named("name"), sheet), "echo");
});

test("a refresh keeps what the user typed", async () => {
  await tap("bag");
  app.enter("typed", named("name"), visible());
  await app.load(visible());
  assert.equal(app.value(named("name"), visible()), "typed");
});

const savingForm = `
  <screen title="Bag"><form id="f" post="/orders">
    <toggle name="offers" value="true" post="/settings"/>
    <text-field name="name"><fallback><text-field name="name" value="old"/></fallback></text-field>
  </form><button id="done" submit="f"/></screen>`;

test("a refresh shows what the server has for an input that saves itself", async () => {
  server.on("GET /bag", savingForm).on("POST /settings", "", { status: 500 });
  await tap("bag");
  const sheet = visible();
  app.enter("false", named("offers"), sheet);
  app.enter("typed", named("name"), sheet);
  assert.equal(app.value(named("offers"), sheet), "false");
  while (!sheet.errorMessage) await wait(5);
  await wait(5);
  await app.load(sheet);
  assert.equal(app.value(named("offers"), sheet), "true");
  assert.equal(app.value(named("name"), sheet), "typed");
});

test("the fallback of a known input is not sent", async () => {
  server.on("GET /bag", savingForm);
  await tap("bag");
  await tap("done");
  assert.equal(server.requests.at(-1), "POST /orders offers=true&name=");
});

test("closing from a screen that is gone does nothing", async () => {
  server.on("POST /latte/heart", "", { status: 204, "nav-close": "screen" });
  await tap("latte");
  const gone = visible();
  await app.setPath([], app.tabs[0].layer);
  await app.perform(find(gone, "heart"), gone);
  assert.deepEqual(titles(), ["Menu"]);
});

test("other servers are refused", async () => {
  for (const address of ["https://evil.test/", "//evil.test/", "http://shop.test:81/", "file:///etc/hosts", "javascript:alert(1)"]) {
    await app.perform(HyperElement.parse(`<item get="${address}"/>`), visible());
  }
  assert.deepEqual(server.requests, ["GET /", "GET /menu"]);
  assert.deepEqual(titles(), ["Menu"]);
});

test("a screen that fails to load says so", async () => {
  server.on("GET /latte", "", { status: 500 });
  await tap("latte");
  assert.equal(visible().phase, "failed");
  assert.equal(visible().title, "Latte");
});

test("a rejected token is replaced once", async () => {
  const asked: boolean[] = [];
  app = newApp((isRejected) => {
    asked.push(isRejected);
    return isRejected ? "new" : "old";
  });
  server.accepts = (token) => token === "Bearer new";
  await app.start();
  assert.deepEqual(server.tokens.slice(-4), ["Bearer old", "Bearer new", "Bearer old", "Bearer new"]);
  assert.deepEqual(asked, [false, true, false, true]);
  assert.equal(visible().title, "Menu");
});

test("a 401 leads to signing in, whatever was asked for", async () => {
  server
    .on("GET /sign-in", '<screen title="Sign in"><button id="in" post="/sign-in"/></screen>')
    .on("POST /sign-in", '<app><tab id="menu" title="Menu" icon="cup" href="/menu"/></app>');
  await tap("latte");
  const old = visible();
  server.accepts = () => false;
  await app.load(old);
  assert.equal(app.tabs.length, 0);
  assert.equal(visible().title, "Sign in");
  // One that was still on its way.
  const signIn = visible();
  await app.load(old);
  assert.equal(visible(), signIn);
  server.accepts = undefined;
  await tap("in");
  assert.deepEqual(titles(), ["Menu"]);
});

test("nothing is restored for someone who is signed out", async () => {
  server.on("GET /sign-in", '<screen title="Sign in"/>');
  await tap("latte");
  server.accepts = () => false;
  await restart();
  assert.deepEqual(app.single?.screens.map((screen) => screen.title), ["Sign in"]);
});

test("restores stacks, sheets and input", async () => {
  await tap("latte");
  await tap("bag");
  const typed = "Zoë <\"&\"> 'x'\n\t2";
  app.enter(typed, named("name"), visible());
  await tap("milk");
  await restart();
  assert.deepEqual(server.requests, ["GET /", "GET /milk"], "only what is visible loads");
  assert.deepEqual(titles(), ["Menu", "Caffè latte", "Bag", "Milk"]);
  // A second time, before the form has loaded.
  await restart();
  const layer = app.tabs[0].layer.presented!;
  await app.setPath([], layer);
  assert.equal(app.value(named("name", layer.root), layer.root), typed);
});

test("restores input the server echoed, but not passwords or sent settings", async () => {
  const form = (name: string) => `
    <screen title="Bag"><form id="checkout" post="/orders">
      <text-field name="name" value="${name}"/><text-field name="secret" kind="password"/>
      <toggle name="offers" value="true" post="/settings"/>
    </form><button id="done" submit="checkout"/></screen>`;
  server.on("GET /bag", form("")).on("POST /orders", form("Zoe"), { status: 422 }).on("POST /settings", "", { status: 204 });
  await tap("bag");
  await tap("done");
  app.enter("hunter2", named("secret"), visible());
  app.enter("false", named("offers"), visible());
  assert.ok(!app.save()!.includes("hunter2"));
  await restart();
  assert.deepEqual(["name", "secret", "offers"].map((name) => app.value(named(name), visible())), ["Zoe", "", "true"]);
});

test("restores a search with its results", async () => {
  server
    .on("GET /menu", '<screen title="Menu"><search name="q" get="/find" target="#r"/><list id="r"/></screen>')
    .on("GET /find?q=mat", '<list id="r"><item id="matcha"/></list>');
  await app.load(visible());
  app.enter("mat", named("q"), visible());
  await restart();
  assert.equal(find(visible(), "r").children[0].id, "matcha");
});

test("restoring survives a changed server and bad data", async () => {
  await app.select("orders");
  await restart();
  assert.equal(app.selectedTab, "orders");
  server.on("GET /", '<app><tab id="menu" title="Menu" href="/menu"/></app>');
  await restart();
  assert.equal(app.selectedTab, "menu");
  const evil = '{"tab":"menu","layers":[{"tab":"menu","screens":[{},{"url":"https://evil.test/"}]}]}';
  for (const bad of ["", "{", "{}", "[1]", '{"tab":1,"layers":[2]}', evil]) {
    app = newApp();
    await app.start({ restoring: bad });
    assert.deepEqual(titles(), ["Menu"]);
  }
});

test("a restore waits for the server", async () => {
  await tap("latte");
  const saved = app.save();
  server.on("GET /", "", { status: 503 });
  app = newApp();
  await app.start({ restoring: saved });
  assert.equal(app.save(), saved);
  server.on("GET /", '<app><tab id="menu" title="Menu" href="/menu"/></app>');
  await app.start();
  assert.deepEqual(titles(), ["Menu", "Caffè latte"]);
});

test("swap styles", () => {
  const outline = ({ tag, children }: HyperElement): string => (children.length ? `<${tag}>${children.map(outline).join("")}</${tag}>` : `<${tag}/>`);
  const expected = {
    outer: "<x/>|<c/>",
    inner: "<b><x/></b>|<c/>",
    append: "<b><a/><x/></b>|<c/>",
    prepend: "<b><x/><a/></b>|<c/>",
    before: "<x/>|<b><a/></b>|<c/>",
    after: "<b><a/></b>|<x/>|<c/>",
    delete: "<c/>",
    none: "<b><a/></b>|<c/>",
  };
  for (const style of swapStyles) {
    const tree = HyperElement.parse('<root><b id="b"><a/></b><c/></root>');
    const swapped = tree.swap(parseTarget("#b", tree)!, style, [HyperElement.parse("<x/>")])!;
    assert.equal(swapped.children.map(outline).join("|"), expected[style], style);
  }
});

// Only on the web

test("a live screen that can't be refreshed says so, and tries again", async () => {
  server.isDown = true;
  await app.load(visible());
  assert.equal(visible().title, "Menu");
  assert.ok(visible().outdatedSince);
  server.isDown = false;
  await app.comeBack(1000);
  assert.equal(visible().outdatedSince, undefined);
});

test("an address opens in the tab it belongs to", async () => {
  const open = async (path: string) => {
    app = newApp();
    await app.start({ link: new URL(path, "http://shop.test/") });
    return [app.selectedTab, ...app.baseLayer!.screens.map((screen) => screen.url.pathname)];
  };
  assert.deepEqual(await open("/"), ["menu", "/menu"]);
  assert.deepEqual(await open("/orders"), ["orders", "/orders"]);
  assert.deepEqual(await open("/orders/7"), ["orders", "/orders", "/orders/7"]);
  assert.deepEqual(await open("/latte"), ["menu", "/menu", "/latte"]);
});

test("a sheet that was opened by its address closes as a screen", async () => {
  server.on("GET /bag", '<screen title="Bag"><button id="cancel" close="sheet"/><item id="milk" get="/milk"/></screen>');
  server.on("GET /milk", '<screen title="Milk"><button id="cancel" close="sheet"/></screen>');
  app = newApp();
  await app.start({ link: new URL("http://shop.test/bag") });
  await tap("milk");
  await restart();
  await tap("cancel");
  assert.deepEqual(titles(), ["Menu"]);
  // Any other screen has no sheet to close.
  await tap("latte");
  await app.perform(HyperElement.parse('<button close="sheet"/>'), visible());
  assert.deepEqual(titles(), ["Menu", "Caffè latte"]);
});

test("an address waits until the user has signed in", async () => {
  server
    .on("GET /sign-in", '<screen title="Sign in"><button id="in" post="/sign-in"/></screen>')
    .on("POST /sign-in", '<app><tab id="orders" title="Orders" href="/orders"/></app>');
  server.accepts = () => false;
  app = newApp();
  await app.start({ link: new URL("http://shop.test/orders/7") });
  assert.equal(visible().title, "Sign in");
  server.accepts = undefined;
  await tap("in");
  assert.equal(visible().title, "Order 7");
});

test("a place brings back the same screens, or loads them again", async () => {
  await tap("latte");
  const latte = visible();
  await tap("bag");
  const place = JSON.parse(JSON.stringify(app.place));
  await app.dismiss(app.tabs[0].layer);
  await app.setPath([], app.tabs[0].layer);
  await app.select("orders");
  const before = server.requests.length;
  assert.ok(app.go(place));
  assert.deepEqual(titles(), ["Menu", "Caffè latte", "Bag"]);
  assert.equal(app.tabs[0].layer.path[0], latte);
  assert.equal(server.requests.length, before);
  // After a reload, none of them is there.
  await restart();
  await app.select("orders");
  app.go({ ...place, layers: [{ cover: false, screens: [place.layers[0].screens[0], { key: "x", url: "http://shop.test/milk", title: "" }] }] });
  await wait(1);
  assert.equal(visible().title, "Milk");
  assert.equal(app.go({ ...place, tab: "gone" }), false);
});

test("a redirect gives the screen its last address", async () => {
  server.on("GET /latte", '<screen title="Moved"><button id="next" get="next"/></screen>', { "x-url": "/drinks/latte" });
  await tap("latte");
  await tap("next");
  assert.equal(server.requests.at(-1), "GET /drinks/next");
});
