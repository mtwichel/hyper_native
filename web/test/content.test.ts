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
