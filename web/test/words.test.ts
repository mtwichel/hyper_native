import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, preview, Registry, type MountOptions, type Words } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// WordsTests.swift, WordsTest.kt and words_test.dart have the same first five.

const german: Partial<Words> = {
  unreachable: "Der Server ist nicht erreichbar.", loadFailed: "Nicht geladen", retry: "Erneut versuchen", discard: "Verwerfen",
  cancel: "Abbrechen", close: "Schließen", timeLeft: "Restzeit", duration: (hours, minutes, seconds) => `${hours}h ${minutes}m ${seconds}s`,
  remove: (label) => `${label} entfernen`, increase: (label) => `${label} erhöhen`, choose: "Auswählen",
};

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => {
  server = new FakeServer()
    .on("GET /", '<app href="/home"/>')
    .on("GET /home", '<screen title="Home"><button label="Edit" get="/edit" open="sheet"/><button label="Save" post="/save"/></screen>')
    .on("GET /edit", `<screen title="Edit"><form guard="Discard your changes?" post="/edit">
      <text-field name="name" label="Name"/><stepper name="count" label="Cups"/>
      <multi-picker name="milk" label="Milk" value="oat"><option value="oat" label="Oat"/></multi-picker>
      <countdown seconds="90"/></form></screen>`);
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

async function open(words?: MountOptions["words"]) {
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, words });
  await wait(20);
}
const buttons = () => [...host.querySelectorAll<HTMLElement>("button")].filter((each) => !each.closest("[hidden], [inert]"));
async function click(label: string) {
  (buttons().findLast((each) => each.textContent === label) ?? assert.fail(`No ${label}`)).click();
  await wait(20);
}
const toasts = () => [...host.querySelectorAll(".h-toast")].map((toast) => toast.textContent);
const input = () => host.querySelector<HTMLInputElement>('input[name="name"]')!;
async function type(text: string) {
  input().value = text;
  input().dispatchEvent(new Event("input", { bubbles: true }));
  await wait(20);
}
const labels = () => [...host.querySelectorAll("dialog [aria-label]")].map((each) => each.getAttribute("aria-label"));

test("a message for an unreachable server is the app's", async () => {
  await open(german);
  server.isDown = true;
  await click("Save");
  assert.deepEqual(toasts(), ["Der Server ist nicht erreichbar."]);
});

test("what is left out is English", async () => {
  await open({ retry: "Erneut versuchen", unreachable: undefined });
  server.isDown = true;
  await click("Save");
  assert.deepEqual(toasts(), ["Can't reach the server. Check your connection and try again."]);
});

test("the buttons of a question are the app's", async () => {
  await open(german);
  await click("Edit");
  await type("Zoë");
  await click("Schließen");
  const question = host.querySelector(".h-alert")!;
  assert.deepEqual([...question.querySelectorAll("button")].map((each) => each.textContent), ["Abbrechen", "Verwerfen"]);
  await click("Verwerfen");
  assert.equal(host.querySelector("dialog"), null);
});

test("a label that is only read aloud is the app's", async () => {
  await open(german);
  await click("Edit");
  for (const label of ["Cups erhöhen", "Decrease Cups", "Oat entfernen", "Restzeit: 0h 1m 30s"]) assert.ok(labels().includes(label), label);
});

test("new words show without losing what was typed", async () => {
  let words: Partial<Words> = {};
  await open(() => words);
  await click("Edit");
  await type("Zoë");
  const field = input();
  assert.ok(labels().includes("Increase Cups"));
  words = german;
  // Anything that draws.
  await type("Zoë B");
  assert.ok(labels().includes("Cups erhöhen") && labels().includes("Oat entfernen"));
  assert.ok(buttons().some((each) => each.textContent === "Auswählen") && buttons().some((each) => each.title === "Schließen"));
  assert.equal(input(), field);
  assert.equal(field.value, "Zoë B");
  await click("Schließen");
  assert.ok(buttons().some((each) => each.textContent === "Verwerfen"));
});

test("a screen that has failed follows new words", async () => {
  let words: Partial<Words> = {};
  server.isDown = true;
  await open(() => words);
  assert.match(host.textContent!, /Couldn't load this.*Try again/);
  words = german;
  await click("Try again");
  assert.match(host.textContent!, /Nicht geladen.*nicht erreichbar.*Erneut versuchen/);
});

test("a preview and an app's own component have them too", () => {
  const registry = new Registry().component("again", (node) => {
    const element = document.createElement("p");
    element.textContent = `${node.words.retry}, ${node.words.cancel}`;
    return element;
  });
  stop = preview(host, "<again/>", { registry, words: { retry: "Erneut versuchen" } });
  assert.equal(host.textContent, "Erneut versuchen, Cancel");
});
