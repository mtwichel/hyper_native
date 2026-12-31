import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperElement } from "../src/core/element.ts";
import { parseTheme } from "../src/core/theme.ts";
import { mount, Registry } from "../src/index.ts";
import { readableOn } from "../src/ui/theme.ts";
import { FakeServer } from "./fake-server.ts";

// The same tests as ServerThemeTests.swift, except that the browser takes care of the ETag.

const host = document.getElementById("app")!;
let server: FakeServer;
let stop = () => {};

const theme = (accent: string) => server.on("GET /theme", `<theme><color name="accent" value="${accent}" dark="#AABBCC"/></theme>`);
const shown = (name: string) => document.documentElement.style.getPropertyValue(`--hyper-${name}`);
const saved = () => localStorage.getItem("hyper theme http://shop.test/");
const asked = () => server.requests.filter((request) => request === "GET /theme").length;

/** As if the page was opened again. */
async function start() {
  stop();
  sessionStorage.clear();
  stop = mount(host, { registry: new Registry(), transport: server.send });
  await wait(20);
}
async function signOut() {
  [...host.querySelectorAll("button")].find((button) => button.textContent === "Sign out")!.click();
  await wait(20);
}

beforeEach(() => {
  localStorage.clear();
  server = new FakeServer()
    .on("GET /", '<app href="/home" theme="/theme"/>')
    .on("GET /home", '<screen title="Home"><button label="Sign out" post="/out"/></screen>')
    .on("POST /out", '<app href="/home"/>');
  theme("#112233");
});
afterEach(() => stop());

test("the theme is fetched and saved", async () => {
  await start();
  assert.equal(shown("accent"), "light-dark(#112233, #AABBCC)");
  assert.equal(shown("on-accent"), "light-dark(#fff, #000)");
  server.isDown = true;
  await start();
  assert.equal(shown("accent"), "light-dark(#112233, #AABBCC)");
  stop();
  assert.equal(shown("accent"), "");
});

test("the saved one shows at once, until a new one arrives", async () => {
  await start();
  theme("#445566");
  stop();
  stop = mount(host, { registry: new Registry(), transport: server.send });
  assert.equal(shown("accent"), "light-dark(#112233, #AABBCC)");
  await wait(20);
  assert.equal(shown("accent"), "light-dark(#445566, #AABBCC)");
});

test("a new theme replaces the last one whole", async () => {
  await start();
  server.on("GET /theme", '<theme><color name="row" value="#010203"/></theme>');
  await start();
  assert.deepEqual([shown("accent"), shown("on-accent"), shown("surface")], ["", "", "light-dark(#010203, #010203)"]);
});

test("the bars get a color that can be read on them, unless there is one", async () => {
  server.on("GET /theme", '<theme><color name="bar" value="#ffff00" dark="#000080"/></theme>');
  await start();
  assert.deepEqual([shown("bar"), shown("on-bar")], ["light-dark(#ffff00, #000080)", "light-dark(#000, #fff)"]);
  server.on("GET /theme", '<theme><color name="on-bar" value="#ff0000"/><color name="bar" value="#ffff00"/></theme>');
  await start();
  assert.equal(shown("on-bar"), "light-dark(#ff0000, #ff0000)");
});

test("a bad answer changes nothing", async () => {
  await start();
  for (const [xml, status] of [["", 500], ['<app href="/sign-in"/>', 401], ["<screen/>", 200], ["<theme>", 200]] as const) {
    server.on("GET /theme", xml, { status });
    await start();
    assert.equal(shown("accent"), "light-dark(#112233, #AABBCC)", xml);
    assert.equal(host.querySelector("h1")?.textContent, "Home");
  }
});

test("a shell without a theme goes back to the app's own", async () => {
  await start();
  await signOut();
  assert.deepEqual([shown("accent"), saved()], ["", null]);
});

test("an answer for an earlier shell is dropped", async () => {
  server.during.set("GET /theme", async () => {
    await wait(5);
    await signOut();
  });
  await start();
  await wait(20);
  assert.ok(server.requests.includes("POST /out"));
  assert.deepEqual([shown("accent"), saved()], ["", null]);
});

test("a theme on another server is not fetched", async () => {
  server.on("GET /", '<app href="/home" theme="http://other.test/theme"/>');
  await start();
  assert.equal(asked(), 0);
});

test("a color that can not be read is left out", () => {
  const colors = parseTheme(HyperElement.parse(`<theme>
    <color name="accent" value="red"/><color name="row" value="#12345"/><color name="danger" value="#+12345"/>
    <color name="warning" value="#123456" dark="black"/><color value="#123456"/><color name="success" value="#00fF00"/>
  </theme>`));
  assert.deepEqual([...colors], [["success", { light: "#00fF00", dark: "#00fF00" }]]);
});

test("text on the accent can be read", () => {
  assert.deepEqual(["#000000", "#7b4f2e", "#f0bd95", "#ffffff"].map(readableOn), ["#fff", "#fff", "#000", "#000"]);
});
