import "./setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import { FakeServer } from "./fake-server.ts";

const gone = '<screen title="Not found"/>';

function start(link?: string) {
  const server = new FakeServer()
    .on("GET /", '<app><tab id="menu" title="Menu" href="/menu"/><tab id="old" title="Old" href="/old"/></app>')
    .on("GET /menu", '<screen title="Menu"/>');
  for (const request of ["GET /old", "GET /menu/9", "POST /menu/9"]) server.on(request, gone, { status: 404 });
  const app = new HyperApp({ home: new URL("http://shop.test/"), transport: server.send, inputs: new Map(), catalogs: ["core/1"] });
  return { server, app, ready: app.start({ link: link ? new URL(link, "http://shop.test/") : undefined }) };
}
const titles = (app: HyperApp) => app.baseLayer!.stack.flatMap((layer) => layer.screens).map((screen) => screen.title);

test("a screen with a 404 shows in a tab, when it opens, and from a link", async () => {
  const { app, ready } = start();
  await ready;
  await app.select("old");
  assert.deepEqual(titles(app), ["Not found"]);
  await app.select("menu");
  await app.perform(HyperElement.parse('<item get="/menu/9"/>'), app.visibleScreen!);
  assert.deepEqual(titles(app), ["Menu", "Not found"]);
  assert.equal(app.visibleScreen!.phase, "loaded");

  const linked = start("/menu/9");
  await linked.ready;
  assert.deepEqual(titles(linked.app), ["Menu", "Not found"]);
});

test("in answer to a swap it takes the place of the screen, and a message leaves that alone", async () => {
  const { app, server, ready } = start();
  await ready;
  const tap = HyperElement.parse('<button post="/menu/9" target="#row"/>');
  await app.perform(tap, app.visibleScreen!);
  assert.deepEqual(titles(app), ["Not found"]);

  server.on("POST /menu/9", "", { status: 404, "Nav-Message": "That's%20gone." });
  await app.perform(tap, app.visibleScreen!);
  assert.equal(app.message?.text, "That's gone.");
  assert.equal(app.visibleScreen!.errorMessage, undefined);
});
