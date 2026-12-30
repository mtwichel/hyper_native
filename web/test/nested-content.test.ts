import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The rule of nested.test.ts, for the components that have a look of their own.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
const find = <T extends HTMLElement>(selector: string) => host.querySelector<T>(selector) ?? assert.fail(`No ${selector}`);
const labelled = (text: string) => [...host.querySelectorAll<HTMLElement>("[data-control]")].find((each) => each.textContent === text)!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("POST /in", "", { status: 204 }).on("POST /out", "", { status: 204 });
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

for (const [name, content, label] of [
  ["a button in a card", '<card post="/out"><text>Out</text><button label="In" post="/in"/></card>', "Out"],
  ["a button in a banner", '<banner title="Out" message="Now" post="/out"><button label="In" post="/in"/></banner>', "Out, Now"],
  ["a chip in a card", '<card post="/out"><text>Out</text><chip post="/in">In</chip></card>', "Out"],
  ["a link in a text", '<text post="/out">Out and <b>about <link post="/in">In</link></b></text>', "Out and about In"],
  ["a link in a row", '<list><row post="/out"><text>Out <link post="/in">In</link></text></row></list>', "Out In"],
] as const) {
  test(`${name} gets its own taps`, async () => {
    await open(content);
    const outer = find(".h-behind");
    assert.equal(outer.getAttribute("aria-label"), label);
    labelled("In").click();
    await wait(20);
    assert.deepEqual(server.requests.slice(2), ["POST /in"]);
    outer.click();
    await wait(20);
    assert.deepEqual(server.requests.slice(2), ["POST /in", "POST /out"]);
  });
}

test("only the link in a sentence is above what lies behind it", async () => {
  await open('<text post="/out">Out <b>and</b> <link post="/in">In</link></text>');
  assert.deepEqual([...host.querySelectorAll(".h-text [data-control]")].map((each) => each.textContent), ["In"]);
});

test("a picture that opens is a control, and a plain chip is not", async () => {
  await open('<card post="/out"><chip>A</chip></card>');
  assert.equal(host.querySelectorAll(".h-behind").length, 0);
  stop();
  await open('<card post="/out"><image src="/a.png" zoom="true"/></card>');
  assert.ok(find(".h-split .h-image-open").hasAttribute("data-control"));
});

test("a row in a list has the padding of one, and nowhere else", async () => {
  await open('<row id="a"><text>A</text></row><list><row><text>B</text><row><text>C</text></row></row></list>');
  assert.deepEqual([...host.querySelectorAll<HTMLElement>(".h-line")].map((row) => row.style.padding), ["0px", "10px 16px", "0px"]);
});
