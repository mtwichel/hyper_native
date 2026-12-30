import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// Text, pictures and people. content_test.dart checks the same.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const find = (selector: string) => host.querySelector<HTMLElement>(selector) ?? assert.fail(`No ${selector}`);
const all = (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)];

async function show(xml: string) {
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${xml}</screen>`);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
async function click(element: HTMLElement) {
  element.click();
  await wait(20);
}

beforeEach(() => {
  server = new FakeServer();
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("lines of text align as the nearest column does", async () => {
  await show('<column align="center"><text>a</text><row><text>b</text></row><column><text>c</text></column><column align="trailing"><text>d</text></column></column>');
  const aligned = all(".h-text").map((text) => text.closest<HTMLElement>(".h-column")!.style.getPropertyValue("--h-align"));
  assert.deepEqual(aligned, ["center", "center", "start", "end"]);
});

test("a sentence can have bold words and links in it", async () => {
  server.on("GET /terms", '<screen title="Terms"/>').on("POST /yes", '<update target="#t"><text id="t">Yes <b>it</b> is</text></update>');
  await show(`<text id="t">
    By <b>continuing</b> you <i>really <b>do</b></i> accept the <link get="/terms">Ter<i>ms</i></link>, <link post="/yes">or not</link> &lt;b&gt; <nope>x</nope>
  </text><text> plain </text>`);
  const [text, plain] = all(".h-text");
  assert.equal(text.textContent, "By continuing you really do accept the Terms, or not <b> x");
  assert.equal(text.querySelectorAll("b").length, 2);
  assert.equal(plain.textContent, "plain");
  const [terms, yes] = text.querySelectorAll<HTMLElement>(".h-tap");
  assert.equal((terms as HTMLAnchorElement).href, "http://shop.test/terms");
  assert.deepEqual([yes.getAttribute("role"), yes.tabIndex], ["button", 0]);
  await click(yes);
  assert.equal(find(".h-text").textContent, "Yes it is");
});

test("a link in text opens a screen", async () => {
  server.on("GET /terms", '<screen title="Terms"/>');
  await show('<text>The <link get="/terms">Terms</link></text>');
  await click(find(".h-text a"));
  assert.equal(all("h1").at(-1)!.textContent, "Terms");
});
