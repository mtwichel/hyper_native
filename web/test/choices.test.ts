import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperElement } from "../src/core/element.ts";
import { allows, suggestions, toggled } from "../src/core/options.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as ChoicesTests.swift, ChoicesTest.kt and choices_test.dart.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("POST /do", "", { status: 204 });
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

async function show(content: string) {
  server.on("GET /home", `<screen>${content}</screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
  server.requests.length = 0;
}
const input = (value: string) => host.querySelector<HTMLInputElement>(`input[value="${value}"]`)!;
const checked = () => [...host.querySelectorAll<HTMLInputElement>("input:checked")].map(({ value }) => value);

const options = '<option value="a"/><option value="b"/><option value="c"/><option value="off" disabled="true"/>';

test("a tap on an option chooses it, unless it is disabled or there are enough", () => {
  const one = HyperElement.parse(`<picker>${options}</picker>`);
  assert.deepEqual(["b", "a", "off"].map((each) => toggled(one, each, "a")), ["b", undefined, undefined]);
  const many = HyperElement.parse(`<multi-picker max="2">${options}</multi-picker>`);
  assert.equal(toggled(many, "b", "a"), "a\nb");
  assert.equal(toggled(many, "a", "a\nb"), "b");
  assert.equal(toggled(many, "c", "a\nb"), undefined);
  assert.deepEqual(["a", "c", "off"].map((each) => allows(many, each, "a\noff")), [true, false, false]);
  const search = HyperElement.parse('<text-field><option value="Lisbon"/><option value="Lima" disabled="true"/></text-field>');
  assert.deepEqual(suggestions(search, "li").map(({ value }) => value), ["Lisbon"]);
});

test("chips and cards are sent with their form, and start at the first option that can be chosen", async () => {
  await show(`<form id="f" post="/do"><picker name="milk" style="chips"><option value="no" label="None" disabled="true"/><option value="oat" label="Oat"/>
      <option value="soy" label="Soy"/></picker><multi-picker id="m" name="extra" style="cards" max="2" value="gone"><option value="a" label="A" detail="+1" icon="add"/>
      <option value="b" label="B"/><option value="c" label="C"/><option value="gone" label="Gone" disabled="true"/></multi-picker>
      <button id="go" submit="true"/></form>`);
  assert.deepEqual(checked(), ["oat", "gone"]);
  input("soy").click();
  input("a").click();
  await wait(10);
  assert.deepEqual(checked(), ["soy", "a", "gone"]);
  assert.deepEqual(["b", "c", "gone", "no"].map((value) => input(value).disabled), [true, true, true, true]);
  input("a").click();
  input("b").click();
  await wait(10);
  host.querySelector<HTMLElement>(".h-form .h-button")!.click();
  await wait(10);
  assert.deepEqual(server.requests, ["POST /do milk=soy&extra=gone&extra=b"]);
});

test("they are one group for the keyboard and a screen reader, and send each change", async () => {
  server.on("PUT /size", '<update target="#s" value="s"/>');
  await show(`<picker id="s" name="size" label="Size" value="m" style="cards" put="/size"><option value="s" label="Small" detail="8 oz" icon="bag"/>
    <option value="m" label="Medium" image="/m.png"/></picker>`);
  const group = host.querySelector('[role="radiogroup"]')!;
  assert.equal(document.getElementById(group.getAttribute("aria-labelledby")!)!.textContent, "Size");
  assert.equal(new Set([input("s").name, input("m").name]).size, 1);
  assert.equal(input("s").parentElement!.textContent, "Small 8 oz");
  assert.ok(input("s").parentElement!.querySelector(":scope > .h-icon"));
  assert.match(input("m").parentElement!.querySelector("img")!.src, /\/m\.png$/);
  input("s").focus();
  input("s").click();
  await wait(20);
  assert.deepEqual(server.requests, ["PUT /size size=s"]);
  assert.equal(document.activeElement, input("s"));
});

test("the other styles show what they can of an option", async () => {
  const extras = '<option value="s" label="Small" detail="8 oz" icon="bag"/><option value="m" label="Medium" disabled="true"/>';
  await show(`<picker name="a" label="A">${extras}</picker><picker name="b" label="B" style="segmented">${extras}</picker>
    <picker name="c" label="C" style="inline">${extras}</picker><multi-picker name="d" label="D">${extras}</multi-picker>`);
  assert.deepEqual([...host.querySelectorAll("option")].map((each) => [each.textContent, each.disabled]), [["Small (8 oz)", false], ["Medium", true]]);
  assert.deepEqual([...host.querySelectorAll(".h-segmented label, .h-inline label")].map((each) => each.textContent),
    ["Small", "Medium", "Small 8 oz", "Medium", "Small 8 oz", "Medium"]);
  assert.deepEqual([...host.querySelectorAll("input[type=radio], input[type=checkbox]")].map((each) => (each as HTMLInputElement).disabled),
    [false, true, false, true, false, true]);
});
