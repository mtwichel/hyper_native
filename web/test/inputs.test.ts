import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// Inputs as the user meets them.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const all = <T extends HTMLElement = HTMLElement>(selector: string) => [...host.querySelectorAll<T>(selector)].filter((each) => !each.closest("[hidden]"));
const one = <T extends HTMLElement = HTMLInputElement>(selector: string) => all<T>(selector)[0] ?? assert.fail(`No ${selector}`);
const button = (label: string) =>
  all("button").find((each) => (each.getAttribute("aria-label") ?? each.textContent) === label) ?? assert.fail(`No button ${label}`);

/** Opens a screen with these inputs in a form, and a button that sends it. */
async function open(inputs: string) {
  server.on("GET /form", `<screen title="Form"><form id="f" post="/send">${inputs}</form><button label="Send" submit="f"/></screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
async function send() {
  button("Send").click();
  await wait(20);
  return server.requests.at(-1);
}
function type(input: HTMLInputElement | HTMLTextAreaElement, value: string) {
  input.value = value;
  input.dispatchEvent(new Event("input", { bubbles: true }));
}
async function reopen() {
  stop();
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}

beforeEach(() => {
  server = new FakeServer().on("GET /", '<app href="/form"/>').on("POST /send", "", { status: 204 });
  history.replaceState(null, "", "/");
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("every input shows its error, and has it read aloud", async () => {
  const options = '<option value="a" label="A"/><option value="b" label="B"/>';
  await open(`<text-field name="n" error="1"/><toggle name="t" error="2"/><stepper name="s" error="3"/>
    <picker name="p" error="4">${options}</picker><picker name="q" style="segmented" error="5">${options}</picker>
    <picker name="r" style="inline" error="6">${options}</picker>`);
  const described = all("[aria-describedby]").map((each) => document.getElementById(each.getAttribute("aria-describedby")!)!.textContent);
  assert.deepEqual(described, ["1", "2", "3", "4", "5", "6"]);
});

test("a text area takes line breaks, sends them unchanged, and keeps them when reopened", async () => {
  await open('<text-area name="notes" label="Notes" value="a&#10;b" min-lines="2" max-lines="4"/>');
  const area = one<HTMLTextAreaElement>("textarea");
  assert.equal(area.value, "a\nb");
  assert.equal(area.rows, 2);
  type(area, "one\ntwo");
  const enter = new KeyboardEvent("keydown", { key: "Enter", cancelable: true });
  area.dispatchEvent(enter);
  assert.ok(!enter.defaultPrevented);
  assert.ok(!server.requests.some((request) => request.startsWith("POST")));
  dispatchEvent(new Event("pagehide"));
  await reopen();
  assert.equal(one<HTMLTextAreaElement>("textarea").value, "one\ntwo");
  assert.equal(await send(), "POST /send notes=one%0Atwo");
});

test("a kind sets the keyboard, autofill and corrections, and an unknown one is text", async () => {
  await open(`<text-field name="a" kind="code" max-length="6"/><text-field name="b" kind="username"/><text-field name="c" kind="url"/>
    <text-field name="d" kind="nope"/><text-field name="e" kind="username" autocapitalize="words" autocorrect="on"/>`);
  const shows = all("input").map((input) =>
    ["type", "inputmode", "autocomplete", "autocapitalize", "autocorrect", "maxlength"].map((name) => input.getAttribute(name) ?? "").join(" "));
  assert.deepEqual(shows, [
    "text numeric one-time-code none off 6", "text  username none off ", "url  url none off ", "text   sentences on ", "text  username words on ",
  ]);
});

test("autofocus moves the focus once", async () => {
  await open('<text-field name="a"/><text-field name="b" autofocus="true"/><button label="Again" post="/again"/>');
  assert.equal((document.activeElement as HTMLInputElement).name, "b");
  one("input").focus();
  server.on("POST /again", '<screen title="Form"><form id="f"><text-field name="a"/><text-field name="b" autofocus="true" error="No"/></form></screen>', { status: 422 });
  button("Again").click();
  await wait(20);
  assert.equal((document.activeElement as HTMLInputElement).name, "a");
});

test("a date field sends local values, saves itself, and stays within its limits", async () => {
  server.on("PUT /when", "", { status: 204 });
  await open(`<date-field name="a" label="Day" value="2027-01-10"/><date-field name="b" kind="time" clearable="true" value="18:00"/>
    <date-field name="c" kind="datetime" min="2027-01-10T08:00" max="2027-01-10T18:00" put="/when"/>`);
  const [day, time, both] = all<HTMLInputElement>("input");
  assert.deepEqual([day.type, time.type, both.type], ["date", "time", "datetime-local"]);
  assert.deepEqual([day.required, time.required], [true, false]);
  type(day, "0002-02-01");
  type(time, "");
  type(both, "2027-01-10T17:30");
  await wait(550);
  assert.deepEqual(server.requests.filter((each) => each.startsWith("PUT")), ["PUT /when c=2027-01-10T17%3A30"]);
  type(both, "2027-01-11T09:00");
  both.dispatchEvent(new Event("blur"));
  assert.equal(both.value, "2027-01-10T18:00");
  await wait(20);
  assert.equal(server.requests.at(-1), "PUT /when c=2027-01-10T18%3A00");
  // Half a year was typed, so the last whole date counts.
  assert.equal(await send(), "POST /send a=2027-01-10&b=&c=2027-01-10T18%3A00");
});

const cities = '<text-field name="city" label="City" get="/cities" target="this" swap="inner"/>';

test("a text field suggests its own options, and takes something else too", async () => {
  await open('<text-field name="roast"><option value="light" label="Light roast"/><option value="dark" label="Dark roast"/></text-field>');
  const input = one("input");
  assert.equal(input.getAttribute("role"), "combobox");
  assert.equal(all("[role=option]").length, 0);
  type(input, "DARK");
  assert.deepEqual(all("[role=option]").map((each) => each.textContent), ["Dark roast"]);
  one("[role=option]").click();
  await wait(0);
  assert.equal(input.value, "dark");
  assert.equal(all("[role=option]").length, 0);
  type(input, "burnt");
  assert.equal(all("[role=option]").length, 0);
  assert.equal(await send(), "POST /send roast=burnt");
});

test("suggestions from the server are chosen with the keyboard, without another request", async () => {
  server.on("GET /cities?city=par", '<response><option value="Paris" label="Paris, France"/><option value="Parma" label="Parma, Italy"/></response>')
    .on("GET /cities?city=parx", "<response/>");
  await open(cities);
  const input = one("input");
  const press = (key: string) => input.dispatchEvent(new KeyboardEvent("keydown", { key, cancelable: true, bubbles: true }));
  type(input, "par");
  await wait(330);
  assert.equal(all("[role=option]").length, 2);
  assert.equal(one(".h-field [role=status]").textContent, "2 suggestions");
  press("ArrowDown");
  press("ArrowDown");
  assert.equal(document.getElementById(input.getAttribute("aria-activedescendant")!)!.textContent, "Parma, Italy");
  const { length } = server.requests;
  press("Enter");
  await wait(330);
  assert.equal(input.value, "Parma");
  assert.equal(server.requests.length, length);
  type(input, "parx");
  await wait(330);
  assert.equal(all("[role=option]").length, 0);
  assert.equal(await send(), "POST /send city=parx");
});

test("late suggestions never replace newer ones, and a failure is quiet", async () => {
  server.on("GET /cities?city=p", '<option value="Late" label="Late"/>').on("GET /cities?city=pa", '<option value="Paris" label="Paris"/>');
  server.during.set("GET /cities?city=p", () => wait(500));
  await open(cities);
  type(one("input"), "p");
  await wait(330);
  type(one("input"), "pa");
  await wait(600);
  assert.deepEqual(all("[role=option]").map((each) => each.textContent), ["Paris"]);
  server.isDown = true;
  type(one("input"), "par");
  await wait(330);
  assert.equal(all(".h-toast").length, 0);
});

test("a multi-picker sends repeated fields, with a search, values of the user's own, and a maximum", async () => {
  await open(`<multi-picker name="x" label="Extras" value="oat" search="true" custom="true" max="3">
    <option value="oat" label="Oat milk"/><option value="soy" label="Soy milk"/><option value="ice" label="Ice"/></multi-picker>`);
  const labels = () => all(".h-options label").map((each) => each.textContent);
  button("Choose").click();
  const search = one(".h-panel .h-input");
  assert.equal(document.activeElement, search);
  type(search, "SOY");
  assert.deepEqual(labels(), ["Soy milk"]);
  one(".h-options input").click();
  type(search, "soy milk");
  assert.equal(all(".h-panel > button").length, 0);
  type(search, " Sugar ");
  search.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", cancelable: true }));
  assert.deepEqual(all(".h-chip").map((each) => each.getAttribute("aria-label")), ["Remove Oat milk", "Remove Soy milk", "Remove Sugar"]);
  assert.deepEqual(all<HTMLInputElement>(".h-options input").map((each) => each.disabled), [false, false, true]);
  assert.equal(await send(), "POST /send x=oat&x=soy&x=Sugar");
  dispatchEvent(new Event("pagehide"));
  await reopen();
  button("Remove Oat milk").click();
  assert.equal(await send(), "POST /send x=soy&x=Sugar");
  button("Remove Soy milk").click();
  button("Remove Sugar").click();
  assert.equal(await send(), "POST /send");
});
