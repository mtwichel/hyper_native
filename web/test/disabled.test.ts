import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import { h, mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as DisabledTests.swift, DisabledTest.kt and disabled_test.dart.

let server: FakeServer;
let app: HyperApp | undefined;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("POST /do", "", { status: 204 });
});
afterEach(() => {
  app?.stop();
  app = undefined;
  stop();
  sessionStorage.clear();
});

/** An app with one screen, without a page. */
async function start(content: string) {
  server.on("GET /home", `<screen>${content}</screen>`);
  app = new HyperApp({
    home: new URL("http://shop.test/"), transport: (request) => server.send(request),
    inputs: new Registry().inputs, catalogs: ["core/1"], isDebug: true,
  });
  await app.start({});
  server.requests.length = 0;
}
const visible = () => app!.visibleScreen!;
const find = (id: string) => visible().content!.first((each) => each.id === id) ?? assert.fail(`No ${id}`);

test("a disabled control does nothing, however it would run", async () => {
  await start(`<button id="tap" post="/do" disabled="true" confirm="Sure?"/><link id="share" share="x" disabled="true"/>
    <text id="appear" post="/do" trigger="appear" disabled="true"/><text id="poll" post="/do" trigger="every 5s" disabled="true"/>
    <text-field id="input" name="n" value="a" put="/do" disabled="true"/>
    <text-field id="search" name="c" value="b" disabled="true"><option value="x" label="X" post="/do"/></text-field>`);
  await app!.tap(find("tap"), visible());
  assert.equal(visible().confirming, undefined);
  await app!.perform(find("tap"), visible());
  await app!.perform(find("share"), visible());
  await app!.appear(find("appear"), visible());
  await app!.poll(find("poll"), visible());
  app!.enter("z", find("input"), visible());
  app!.choose({ value: "x", label: "X" }, find("search"), visible());
  await wait(10);
  assert.equal(app!.value(find("input"), visible()), "a");
  assert.equal(app!.value(find("search"), visible()), "b");
  assert.deepEqual(server.requests, []);
});

test("a form is not sent through a disabled button, or while it is disabled itself", async () => {
  await start(`<form id="f" post="/do"><text-field id="n" name="n"/><button id="off" submit="true" disabled="true"/></form>
    <form id="g" post="/do" trigger="change" disabled="true"><text-field id="m" name="m"/><button id="on" submit="true"/></form>`);
  await app!.tap(find("off"), visible());
  await app!.tap(find("on"), visible());
  app!.submitFrom(find("n"), visible());
  app!.enter("z", find("m"), visible());
  await wait(10);
  assert.deepEqual(server.requests, []);
});

test("the value of a disabled input is not sent, and a hidden one can stand in", async () => {
  await start(`<form id="f" post="/do"><text-field name="a" value="1" disabled="true"/><hidden name="a" value="2"/>
    <hidden name="b" value="3" disabled="true"/><multi-picker name="c" marker="d" disabled="true"/><toggle name="e"/>
    <button id="go" submit="true"/></form>`);
  await app!.tap(find("go"), visible());
  assert.deepEqual(server.requests, ["POST /do a=2&e=false"]);
});

test("an update turns a control off and on, also while its change or its question waits", async () => {
  await start(`<text-field id="n" name="n" put="/do"/><button id="ask" post="/do" confirm="Sure?"/>
    <text id="late" post="/do" trigger="appear" disabled="true"/><button id="flip" post="/flip"/>`);
  server.on("POST /flip", '<response><update target="#n" disabled="true"/><update target="#ask" disabled="true"/><update target="#late" disabled="false"/></response>');
  await app!.appear(find("late"), visible());
  app!.enter("z", find("n"), visible(), 20);
  await app!.tap(find("ask"), visible());
  const question = visible().confirming!;
  await app!.tap(find("flip"), visible());
  await app!.perform(question, visible());
  await wait(40);
  assert.deepEqual(server.requests, ["POST /flip"]);
  await app!.appear(find("late"), visible());
  assert.deepEqual(server.requests, ["POST /flip", "POST /do"]);
});

test("whatever is disabled looks so, and says so, also a component of the app's own", async () => {
  server.on("GET /home", `<screen><column id="c">
    <card get="/x" disabled="true"><text>Card</text></card><person post="/do" disabled="true"/>
    <card post="/do" disabled="true"><button label="Inside" post="/do"/></card><menu label="More" disabled="true"/>
    <text-field name="a" disabled="true"/><stepper name="b" value="3" disabled="true"/><stars name="d" disabled="true"/></column>
    <button label="Flip" post="/flip"/></screen>`);
  server.on("POST /flip", '<update target="#c" swap="inner"><stepper name="b" value="0"/></update>');
  let knows: boolean | undefined;
  const registry = new Registry("test/1")
    .component("person", (node) => (knows = node.isDisabled, h("div", { class: "person" }, "Zoe")))
    .input("stars", (node) => h("div", { class: "stars" }, h("button", { onclick: () => (node.value = "5") }, "Five")));
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
  server.requests.length = 0;
  assert.equal(knows, true);
  const column = host.querySelector(".h-column")!;
  assert.deepEqual([...column.children].map((each) => each.classList.contains("h-disabled")), Array(7).fill(true));
  const card = column.querySelector(".h-tap:has(> .h-card)")!;
  assert.deepEqual(["href", "tabindex", "aria-disabled"].map((name) => card.getAttribute(name)), [null, null, "true"]);
  assert.deepEqual([...column.querySelectorAll<HTMLButtonElement>("button, input")].map((each) => each.disabled),
    [true, false, true, true, true, true, true]);
  for (const each of column.querySelectorAll<HTMLElement>(".h-card, .person, .h-behind, .stars button")) each.click();
  await wait(10);
  assert.deepEqual(server.requests, []);
});

test("what an update turns on works again, except where a limit is reached", async () => {
  server.on("GET /home", '<screen><stepper id="s" name="b" disabled="true"/><button label="Flip" post="/flip"/></screen>');
  server.on("POST /flip", '<update target="#s" disabled="false"/>');
  stop = mount(host, { registry: new Registry(), transport: server.send });
  await wait(20);
  const steps = () => [...host.querySelectorAll<HTMLButtonElement>(".h-step")].map((each) => each.disabled);
  assert.deepEqual(steps(), [true, true]);
  host.querySelector<HTMLElement>(".h-button.h-plain")!.click();
  await wait(20);
  assert.deepEqual(steps(), [true, false]);
  assert.equal(host.querySelector(".h-disabled"), null);
});
