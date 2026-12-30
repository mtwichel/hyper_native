import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

async function open(content: string, registry = new Registry("test/1").component("person", (node) => {
  const element = h("div", {}, node.string("name"));
  const inside = h("div");
  node.fill(inside);
  element.append(inside);
  return element;
})) {
  server.on("GET /home", `<screen title="Home">${content}</screen>`);
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
}
const find = <T extends HTMLElement>(selector: string) => host.querySelector<T>(selector) ?? assert.fail(`No ${selector}`);

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /zoe", '<screen title="Zoe"/>');
  server.on("POST /accept", "", { status: 204 }).on("POST /open", "", { status: 204 });
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("a control inside another gets its own taps, and only it is busy", async () => {
  await open('<person name="Zoe" post="/open"><button label="Accept" post="/accept"/></person>');
  const [outer, inner] = [find(".h-behind"), find(".h-button.h-plain")];
  assert.ok(!outer.contains(inner), "neither is inside the other");
  assert.equal(outer.getAttribute("aria-label"), "Zoe");
  let whileBusy: (string | null)[] = [];
  server.during.set("POST /accept", async () => {
    await wait(5);
    whileBusy = [outer.getAttribute("aria-busy"), inner.getAttribute("aria-busy")];
  });
  inner.click();
  await wait(20);
  assert.deepEqual(whileBusy, [null, "true"]);
  assert.deepEqual(server.requests.slice(2), ["POST /accept"]);
  outer.click();
  await wait(20);
  assert.deepEqual(server.requests.slice(2), ["POST /accept", "POST /open"]);
});

test("the outer one is still a link, and an input inside counts as a control", async () => {
  await open('<person name="Zoe" get="/zoe"><row><toggle name="on" label="On"/></row></person>');
  assert.equal(find<HTMLAnchorElement>("a.h-behind").href, "http://shop.test/zoe");
  find("input").click();
  await wait(20);
  assert.equal(location.pathname, "/home");
  find("a.h-behind").click();
  await wait(20);
  assert.equal(location.pathname, "/zoe");
});

test("a control appears inside without the outer one losing its place", async () => {
  server.on("POST /accept", '<update target="#in" swap="append"><button label="Undo" post="/undo"/></update>');
  await open('<person name="Zoe" get="/zoe"><row id="in"/></person><button label="Go" post="/accept"/>');
  assert.equal(host.querySelectorAll(".h-behind").length, 0);
  find(".h-button.h-plain").click();
  await wait(20);
  assert.equal(host.querySelectorAll(".h-split > .h-behind").length, 1);
  assert.equal(host.querySelectorAll(".h-split .h-button").length, 1);
});
