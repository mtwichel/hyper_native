import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
const button = (label: string) => [...host.querySelectorAll("button")].find((button) => button.textContent === label)!;
async function click(label: string) {
  button(label).click();
  await wait(20);
}
const isOpen = (header: string) => button(header).getAttribute("aria-expanded") === "true";
const shows = (text: string) => host.textContent!.includes(text);

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>');
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

const sections = (more = "") => `<section header="Extra" footer="Foot" collapsible="true" ${more}><item title="Row"/></section>`;

for (const [place, before, after] of [["a list", "<list>", "</list>"], ["a column", "<column>", "</column>"]] as const) {
  test(`a tap opens and closes a section in ${place}, with no request`, async () => {
    await open(before + sections() + after);
    assert.equal(isOpen("Extra"), false);
    assert.ok(!shows("Row") && !shows("Foot"));
    const requests = server.requests.length;
    button("Extra").focus();
    await click("Extra");
    assert.ok(isOpen("Extra") && shows("Row") && shows("Foot"));
    assert.equal(document.activeElement, button("Extra"));
    await click("Extra");
    assert.ok(!isOpen("Extra") && !shows("Row"));
    assert.equal(server.requests.length, requests);
  });
}

test("the server says how a section starts, and one without a header is open", async () => {
  await open(`<list>${sections('expanded="true"')}<section collapsible="true"><item title="Bare"/></section></list>`);
  assert.ok(isOpen("Extra") && shows("Row") && shows("Bare"));
});

test("a section after a closed one keeps its header", async () => {
  await open(`<list>${sections()}<section header="Next"><item title="Shown"/></section></list>`);
  assert.ok(shows("Next") && shows("Shown") && !shows("Row"));
});

test("what the user opened stays open when a swap brings the same section", async () => {
  server.on("POST /again", `<update target="#l" swap="inner">${sections()}<section id="b" header="New name" collapsible="true"><item title="Bee"/></section></update>`);
  await open(`<list id="l">${sections()}<section id="b" header="B" collapsible="true"><item title="Bee"/></section></list><button label="Again" post="/again"/>`);
  await click("Extra");
  await click("B");
  await click("Again");
  assert.ok(isOpen("Extra") && isOpen("New name"));
});

test("inputs in a closed section are sent, and an error opens it", async () => {
  const form = (error = "") => `<form id="f" post="/save" target="this"><list><section header="Extra" collapsible="true"><text-field name="a" value="1" ${error}/></section></list><button label="Save" submit=""/></form>`;
  server.on("POST /save", form('error="Too short"'));
  await open(form());
  await click("Extra");
  const input = host.querySelector("input")!;
  input.value = "2";
  input.dispatchEvent(new Event("input", { bubbles: true }));
  await click("Extra");
  assert.equal(host.querySelector("input"), null);
  await click("Save");
  assert.match(server.requests.at(-1)!, /a=2/);
  assert.ok(isOpen("Extra") && shows("Too short"));
  await click("Extra");
  assert.ok(!isOpen("Extra"));
  await click("Save");
  assert.ok(isOpen("Extra"));
});
