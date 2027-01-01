import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, preview, Registry, SentRequests, type Node } from "../src/index.ts";

// PreviewTests.swift, PreviewTest.kt and preview_test.dart have the same.

const registry = new Registry("coffee/1")
  .component("drink-card", (node) => h("div", { class: "drink-card" }, node.string("name"), " ", node.string("price")))
  .input("star-rating", (node: Node) => h("button", { onclick: () => (node.value = String(Number(node.value) + 1)) }, `${node.value} stars`), () => "0");

const host = document.getElementById("app")!;
const button = (text: string) =>
  [...host.querySelectorAll<HTMLElement>("a, button, [role=button]")].find((each) => each.textContent!.includes(text)) ?? assert.fail(`No ${text}`);
let sent: SentRequests;
let stop = () => {};
beforeEach(() => (sent = new SentRequests()));
afterEach(() => stop());
const draw = (markup: string) => (stop = preview(host, markup, { registry, sent }));
async function tap(text: string) {
  button(text).click();
  await wait(5);
}

test("what is drawn changes with the markup", () => {
  draw('<drink-card name="Latte" price="$4.50"/>');
  const latte = host.innerHTML;
  assert.match(latte, /<div class="drink-card">Latte \$4\.50<\/div>/);
  stop();
  assert.equal(host.innerHTML, "");
  draw('<drink-card name="Mocha" price="$4.50"/>');
  assert.notEqual(host.innerHTML, latte);
});

test("a tap says what would have been sent", async () => {
  draw(`<drink-card name="Latte" get="/menu/latte?size=large" open="push"/>
    <drink-card name="Mocha" delete="/bag/7" confirm="Remove it?"/>
    <form post="/reviews" id="review"><star-rating name="stars" value="4"/><text-field name="words"/></form>
    <button label="Send" submit="review"/>`);
  await tap("Latte");
  await tap("Mocha");
  await tap("4 stars");
  assert.ok(button("5 stars"));
  const input = host.querySelector("input")!;
  input.value = "Very good";
  input.dispatchEvent(new Event("input", { bubbles: true }));
  await tap("Send");
  // No screen opened, so everything is still there.
  await tap("Latte");
  assert.deepEqual(sent.requests, [
    "GET /menu/latte?size=large", "DELETE /bag/7", "POST /reviews stars=5&words=Very+good", "GET /menu/latte?size=large",
  ]);
});

test("an input that saves itself", async () => {
  draw('<star-rating name="stars" put="/stars"/>');
  await tap("0 stars");
  assert.deepEqual(sent.requests, ["PUT /stars stars=1"]);
});

test("what is wrong is said", () => {
  assert.throws(() => draw("<text>"));
});

test("a whole screen", async () => {
  draw('<screen title="Menu"><list><item title="Latte" get="/menu/latte"/></list></screen>');
  assert.match(host.textContent!, /Menu/);
  await tap("Latte");
  assert.deepEqual(sent.requests, ["GET /menu/latte"]);
});
