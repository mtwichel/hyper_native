import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import type { AddressInfo } from "node:net";
import type { Server } from "node:http";
import { coffeeApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

let server: Server;
let base: string;
let now = 0;
const store = new Store(() => now, 1000);

before(async () => {
  server = await coffeeApp(store).listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(() => server.close());

const send = async (method: string, path: string, form?: Record<string, string>) => {
  const response = await fetch(base + path, { method, body: form && new URLSearchParams(form) });
  return { status: response.status, headers: response.headers, xml: await response.text() };
};

test("a form with a mistake comes back filled in", async () => {
  const { status, xml } = await send("POST", "/bag?drink=latte", { size: "l", milk: "oat", shots: "2", name: " " });
  assert.equal(status, 422);
  assert.match(xml, /<cup-size name="size" value="l"\/>/);
  assert.match(xml, /error="We need a name/);
});

test("what a customer types is escaped", async () => {
  await send("POST", "/bag?drink=latte", { size: "m", milk: "oat", shots: "0", name: `<b a="1">&` });
  const { xml } = await send("GET", "/bag");
  assert.match(xml, /for &lt;b a=&quot;1&quot;&gt;&amp;/);
});

test("placing an order closes the sheet, switches tab and opens the order", async () => {
  const { headers, xml } = await send("POST", "/orders");
  const order = store.orders[0];
  assert.equal(headers.get("nav-close"), "sheet");
  assert.equal(headers.get("nav-tab"), "orders");
  assert.equal(headers.get("nav-open"), `push /orders/${order.id}`);
  assert.equal(headers.get("cache-group-invalidation"), `"orders", "bag", "bag-count"`);
  assert.match(xml, /<update target="#tab-orders" badge="1"\/>/);
});

test("a finished order stops polling and clears the badge", async () => {
  const path = `/orders/${store.orders[0].id}/progress`;
  assert.match((await send("GET", path)).xml, /trigger="every 2s"/);
  now += 10_000;
  const { xml } = await send("GET", path);
  assert.doesNotMatch(xml, /trigger/);
  assert.match(xml, /target="#tab-orders" badge=""/);
});

test("unknown paths and drinks are 404", async () => {
  assert.equal((await send("GET", "/nope")).status, 404);
  assert.equal((await send("GET", "/menu/tea")).status, 404);
});
