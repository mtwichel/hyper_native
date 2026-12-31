import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as AccessoryTests.swift, AccessoryTest.kt and accessory_test.dart, in the same order.

let server: FakeServer;
let stop = () => {};
let made = 0;
const host = document.getElementById("app")!;
const place = () => host.querySelector<HTMLElement>(".h-accessory")!;
const title = () => [...host.querySelectorAll("h1")].filter((each) => !each.closest("[hidden], [inert]")).at(-1)?.textContent;

const shell = (inside = "") => `
  <app>
    <tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/>
    <accessory id="now">${inside}</accessory>
  </app>`;
const player = '<player id="player" song="Blue" get="/playing" open="sheet"/>';

async function open() {
  history.replaceState(null, "", "/");
  const registry = new Registry().component("player", (node) => {
    made++;
    const element = h("div", { class: "player" });
    const update = () => void (element.textContent = node.string("song") ?? "");
    update();
    return { element, update };
  });
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
}
async function click(label: string) {
  const all = [...host.querySelectorAll<HTMLElement>("button, a, [role=button]")];
  (all.findLast((each) => !each.closest("[hidden], [inert]") && each.textContent!.includes(label)) ?? assert.fail(`Nothing says ${label}`)).click();
  await wait(20);
}

beforeEach(() => {
  made = 0;
  server = new FakeServer().on("GET /", shell())
    .on("GET /home", `
      <screen title="Home">
        <button label="Play" post="/play"/><button label="Next" post="/next"/><button label="Stop" post="/stop"/>
        <button label="Ask" post="/ask"/><button label="Item" get="/item" open="push"/><button label="Leave" post="/leave"/>
      </screen>`)
    .on("GET /item", '<screen title="Item"/>')
    .on("GET /more", '<screen title="More"/>')
    .on("GET /playing", '<screen title="Playing"><button label="Pause" post="/next"/></screen>')
    .on("POST /play", `<update target="#now" swap="inner">${player}</update>`)
    .on("POST /next", '<update target="#player" song="Green"/>')
    .on("POST /stop", '<update target="#now" swap="inner"/>')
    .on("POST /ask", '<update target="#now" swap="inner"><button label="Cancel it" confirm="Sure?" post="/lost"/></update>')
    .on("POST /leave", '<app href="/welcome"/>')
    .on("GET /welcome", '<screen title="Welcome"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("it is filled, changed and emptied, and takes no room while empty", async () => {
  await open();
  assert.equal(place().hidden, true);
  await click("Play");
  assert.equal(place().hidden, false);
  assert.equal(place().textContent, "Blue");
  await click("Next");
  assert.equal(place().textContent, "Green");
  await click("Stop");
  assert.equal(place().hidden, true);
  assert.equal(place().childElementCount, 0);
});

test("it stays the same through pushes and changes of tab", async () => {
  server.on("GET /", shell(player));
  await open();
  const element = place().querySelector(".player");
  assert.ok(element);
  await click("Item");
  assert.equal(title(), "Item");
  await click("More");
  assert.equal(title(), "More");
  assert.equal(place().querySelector(".player"), element);
  assert.equal(made, 1);
});

test("what it opens belongs to the visible screen, and is over it", async () => {
  server.on("GET /", shell(player));
  await open();
  await click("More");
  await click("Blue");
  assert.equal(title(), "Playing");
  const sheet = host.querySelector("dialog")!;
  assert.equal(sheet.querySelector(".h-accessory"), null);
  await click("Pause");
  assert.equal(place().textContent, "Green");
});

test("its questions and errors show on the visible screen", async () => {
  await open();
  await click("Ask");
  await click("Item");
  await click("Cancel it");
  assert.match(host.querySelector(".h-alert")!.textContent!, /Sure\?/);
  assert.ok(!server.requests.includes("POST /lost"));
  [...host.querySelectorAll<HTMLElement>(".h-alert button")].at(-1)!.click();
  await wait(20);
  assert.ok(server.requests.includes("POST /lost"));
  assert.equal(title(), "Item");
  assert.ok(host.querySelector(".h-screen:not([inert]) .h-toast"));
});

test("signing in or out clears it", async () => {
  server.on("GET /", shell(player));
  await open();
  await click("Leave");
  assert.equal(title(), "Welcome");
  assert.equal(place().hidden, true);
  assert.equal(place().childElementCount, 0);
});

test("an app without tabs has one too", async () => {
  server.on("GET /", `<app href="/home"><accessory id="now">${player}</accessory></app>`);
  await open();
  await click("Item");
  assert.equal(place().textContent, "Blue");
});
