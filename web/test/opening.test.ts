import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// Opening an address, with and without someone who is signed in.

const host = document.getElementById("app")!;
const tabs = '<tab id="menu" title="Menu" icon="home" href="/menu"/><tab id="orders" title="Orders" icon="receipt" href="/orders"/>';
/** Anyone may ask for these. */
const open = ["/sign-in", "/sign-in/code", "/sign-up"];

let server: FakeServer;
let isSignedIn: boolean;
let stop = () => {};

async function visit(path: string) {
  stop();
  history.pushState(null, "", path);
  await reload();
}
async function reload() {
  stop();
  stop = mount(host, {
    registry: new Registry(), isDebug: true,
    transport: async (request) => {
      const { pathname } = request.url;
      if (pathname === "/enter") isSignedIn = true;
      if (isSignedIn || open.includes(pathname)) return server.send(request);
      server.requests.push(`401 ${pathname}`);
      const headers = new Headers({ "content-type": "application/vnd.hyper+xml" });
      return { status: 401, url: request.url, headers, body: '<app href="/sign-in"/>' };
    },
  });
  await wait(30);
}

const isVisible = (element: Element) => !element.closest("[hidden], [inert]");
const all = (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)].filter(isVisible);
const title = () => all("h1").at(-1)?.textContent;
const tab = () => all('.h-tab[aria-current="page"]')[0]?.textContent;
async function click(label: string) {
  const found = all("button, a").findLast((each) => (each.textContent ?? "").includes(label)) ?? assert.fail(`Nothing says ${label}`);
  found.click();
  await wait(30);
}
async function back() {
  history.back();
  await wait(50);
}

beforeEach(() => {
  isSignedIn = false;
  server = new FakeServer()
    .on("GET /", `<app>${tabs}</app>`)
    .on("POST /enter", `<app>${tabs}</app>`)
    .on("GET /menu", '<screen title="Menu"/>')
    .on("GET /orders", '<screen title="Orders"/>')
    .on("GET /orders/7", '<screen title="Order 7"/>')
    .on("GET /receipts/7", '<screen title="Receipt 7" tab="orders"/>')
    .on("GET /sign-in", '<screen title="Sign in"><button label="Enter" post="/enter"/><item title="Use a code" get="/sign-in/code"/></screen>')
    .on("GET /sign-in/code", '<screen title="Code"><button label="Enter" post="/enter"/></screen>')
    .on("GET /sign-up", '<screen title="Sign up"><button label="Enter" post="/enter"/></screen>');
});
afterEach(() => {
  stop();
  stop = () => {};
  sessionStorage.clear();
  history.replaceState(null, "", "/");
});

test("signing in at the sign-in address shows the first tab", async () => {
  await visit("/sign-in");
  assert.equal(title(), "Sign in");
  await click("Enter");
  assert.equal(title(), "Menu");
  assert.equal(location.pathname, "/menu");
});

test("any other public address is shown, and is not in the way after signing in", async () => {
  await visit("/sign-up");
  assert.equal(title(), "Sign up");
  await click("Enter");
  assert.equal(title(), "Menu");
});

test("the server can name another start", async () => {
  server.on("POST /enter", `<app start="/orders/7">${tabs}</app>`);
  await visit("/sign-in");
  await click("Enter");
  assert.equal(title(), "Order 7");
  assert.equal(tab(), "Orders");
});

test("a protected address is shown after signing in, whatever the start", async () => {
  server.on("POST /enter", `<app start="/menu">${tabs}</app>`);
  await visit("/orders/7");
  assert.equal(title(), "Sign in");
  await click("Enter");
  assert.equal(title(), "Order 7");
});

test("a protected address waits through a reload", async () => {
  await visit("/orders/7");
  dispatchEvent(new Event("pagehide"));
  await reload();
  assert.equal(title(), "Sign in");
  await click("Enter");
  assert.equal(title(), "Order 7");
});

test("the back button does not return to signing in", async () => {
  await visit("/sign-in");
  await click("Use a code");
  await click("Enter");
  assert.equal(title(), "Menu");
  await back();
  assert.equal(title(), "Menu");
});

test("nor does it in an app without tabs", async () => {
  server.on("POST /enter", '<app href="/menu"/>').on("GET /sign-in/code", '<screen title="Code"><item title="Again" get="/sign-up"/></screen>');
  await visit("/sign-in");
  await click("Use a code");
  await click("Again");
  await click("Enter");
  assert.equal(title(), "Menu");
  await back();
  assert.equal(title(), "Menu");
});

test("a screen says which tab it belongs to", async () => {
  isSignedIn = true;
  await visit("/receipts/7");
  assert.equal(title(), "Receipt 7");
  assert.equal(tab(), "Orders");
  await click("Orders");
  assert.equal(title(), "Orders");
});

test("a screen that was opened inside the app stays in its tab", async () => {
  isSignedIn = true;
  server.on("GET /menu", '<screen title="Menu"><item title="Receipt" get="/receipts/7"/></screen>');
  await visit("/");
  await click("Receipt");
  assert.equal(title(), "Receipt 7");
  assert.equal(tab(), "Menu");
});
