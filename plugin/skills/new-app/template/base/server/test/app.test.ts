import assert from "node:assert/strict";
import type { Server } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { createApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

let server: Server;
let base: string;
before(async () => {
  server = await createApp(new Store()).listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(() => server.close());

const send = async (method: string, path: string, form?: Record<string, string>) => {
  const response = await fetch(base + path, { method, body: form && new URLSearchParams(form) });
  return { status: response.status, headers: response.headers, xml: await response.text() };
};

test("every tab opens", async () => {
  const { xml } = await send("GET", "/");
  const tabs = [...xml.matchAll(/<tab [^>]*href="([^"]+)"/g)].map((match) => match[1]);
  assert.ok(tabs.length > 0);
  for (const tab of tabs) assert.equal((await send("GET", tab)).status, 200, tab);
});

test("a new item closes the sheet and refreshes the list", async () => {
  const { status, headers } = await send("POST", "/items", { title: "Tea & <cake>", notes: "" });
  assert.equal(status, 204);
  assert.equal(headers.get("nav-close"), "sheet");
  assert.equal(headers.get("cache-group-invalidation"), '"items"');
  assert.match((await send("GET", "/items")).xml, /Tea &amp; &lt;cake&gt;/);
});

test("a form with a mistake comes back filled in", async () => {
  const { status, xml } = await send("POST", "/items", { title: " ", notes: "Keep me" });
  assert.equal(status, 422);
  assert.match(xml, /error="Give it a title\."/);
  assert.match(xml, /value="Keep me"/);
});
