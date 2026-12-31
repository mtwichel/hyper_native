import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import type { HyperEvent } from "../src/core/events.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as EventTests.swift, EventTest.kt and event_test.dart, in the same order.

let server: FakeServer;
let app: HyperApp;
let events: HyperEvent[];

/** What happened since the last time, as short lines. */
async function told() {
  await wait(5);
  return events.splice(0).map(({ kind, url, method, status, id }) => [kind, method, url.pathname + url.search, status, id].filter((part) => part !== undefined).join(" "));
}
const find = (id: string) => app.visibleScreen!.content!.first((element) => element.id === id)!;
const tap = (id: string) => app.tap(find(id), app.visibleScreen!);

beforeEach(async () => {
  events = [];
  server = new FakeServer()
    .on("GET /", '<app><tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/></app>')
    .on("GET /home", `
      <screen title="Home">
        <button id="open" get="/item?from=home" open="push"/>
        <form id="find" get="/results" open="push"><text-field name="q"/><button id="go" submit=""/></form>
        <form id="save" post="/save"><text-field name="secret"/></form>
        <button id="send" submit="save"/>
        <button id="copy" copy="K7"/>
        <button id="lost" get="/lost" open="push"/>
        <button id="again" get="/item" open="replace"/>
        <button id="live" get="/live" target="this" trigger="every 5s"/>
        <countdown id="over" seconds="0" get="/over" target="this"/>
      </screen>`)
    .on("GET /item?from=home", '<screen title="Item"><button id="done" close="screen"/></screen>')
    .on("GET /item", '<screen title="Item"/>')
    .on("GET /results?q=hush", '<screen title="Results"/>')
    .on("GET /more", '<screen title="More"/>')
    .on("POST /save", "", { status: 204 });
  app = new HyperApp({
    home: new URL("http://shop.test/"), transport: (request) => server.send(request),
    inputs: new Map([["text-field", () => ""]]), catalogs: ["core/1"], copy: async () => true, onEvent: (event) => events.push(event),
  });
  await app.start();
});

test("a screen is told about when it shows, also by going back and in another tab", async () => {
  assert.deepEqual(await told(), ["screen /home 200"]);
  await tap("open");
  assert.deepEqual(await told(), ["control GET /item open", "screen /item 200"]);
  await app.setPath([], app.baseLayer!);
  assert.deepEqual(await told(), ["screen /home 200"]);
  await app.select("more");
  await app.select("home");
  assert.deepEqual(await told(), ["screen /more 200", "screen /home 200"]);
  await app.load(app.visibleScreen!);
  assert.deepEqual(await told(), []);
  await tap("again");
  assert.deepEqual(await told(), ["control GET /item again", "screen /item 200"]);
});

test("a control is told about when the user used it", async () => {
  await told();
  await tap("copy");
  await tap("send");
  assert.deepEqual(await told(), ["control /home copy", "control POST /save send"]);
  await app.poll(find("live"), app.visibleScreen!);
  assert.deepEqual(await told(), ["failure GET /live 404"]);
  await app.runDue(app.visibleScreen!);
  assert.deepEqual(await told(), ["failure GET /over 404"]);
  await tap("open");
  await told();
  await tap("done");
  assert.deepEqual(await told(), ["control /item done", "screen /home 200"]);
});

test("values of forms are left out", async () => {
  await told();
  app.enter("hush", find("find").first((element) => element.tag === "text-field")!, app.visibleScreen!);
  await tap("go");
  assert.deepEqual(server.requests.at(-1), "GET /results?q=hush");
  assert.deepEqual(await told(), ["control GET /results go", "screen /results 200"]);
  await app.setPath([], app.baseLayer!);
  server.on("GET /results?q=hush", "", { status: 500 });
  await tap("go");
  assert.deepEqual(await told(), ["screen /home 200", "control GET /results go", "failure GET /results 500"]);
  assert.ok(!JSON.stringify(events).includes("hush"));
});

test("a failed request is told about, with its status if it got one", async () => {
  await told();
  server.on("POST /save", "", { status: 503 });
  await tap("send");
  assert.deepEqual(await told(), ["control POST /save send", "failure POST /save 503"]);
  server.isDown = true;
  await tap("send");
  assert.deepEqual(await told(), ["control POST /save send", "failure POST /save"]);
  server.isDown = false;
  server.on("POST /save", "<oops", { status: 200 });
  await tap("send");
  assert.deepEqual(await told(), ["control POST /save send", "failure /save 200"]);
  await tap("lost");
  assert.deepEqual(await told(), ["control GET /lost lost", "failure GET /lost 404"]);
});
