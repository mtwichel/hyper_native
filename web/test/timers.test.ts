import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, mock, test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import { clockText, delayOf, secondsLeft, spokenTime } from "../src/core/timers.ts";
import { english } from "../src/core/words.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// `trigger="after 20s"` in docs/protocol.md. TimerTests.swift, TimerTest.kt and timer_test.dart have the same tests.

let server: FakeServer;
let app: HyperApp;
const later = (seconds: number) => mock.timers.tick(seconds * 1000);
const posts = () => server.requests.filter((request) => request.startsWith("POST"));
const due = () => app.runDue(app.visibleScreen!);
const perform = (xml: string) => app.perform(HyperElement.parse(xml), app.visibleScreen!);

beforeEach(async () => {
  mock.timers.reset();
  mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  server = new FakeServer()
    .on("GET /", '<app href="/home"/>')
    .on("GET /home", '<screen title="Home"><text id="t" post="/late" trigger="after 20s">Soon</text></screen>')
    .on("GET /other", '<screen title="Other"/>')
    .on("POST /late", "")
    .on("POST /new", '<update target="#t"><text id="t" post="/late" trigger="after 20s">New</text></update>')
    .on("POST /gone", '<update target="#t" swap="delete"/>');
  app = new HyperApp({
    home: new URL("http://shop.test/"), inputs: new Map(), catalogs: ["core/1"], transport: server.send,
    isKnown: (tag) => tag === "known",
  });
  await app.start();
});

test("it fires once, that long after it arrived", async () => {
  assert.equal(app.untilDue(app.visibleScreen!), 20_000);
  later(19);
  await due();
  assert.deepEqual(posts(), []);
  assert.equal(app.untilDue(app.visibleScreen!), 1000);
  later(1);
  await due();
  await due();
  assert.deepEqual(posts(), ["POST /late"]);
  assert.equal(app.untilDue(app.visibleScreen!), undefined);
});

test("a new element with the same id starts again", async () => {
  later(15);
  await perform('<button post="/new"/>');
  later(15);
  await due();
  assert.deepEqual(posts(), ["POST /new"]);
  later(5);
  await due();
  assert.deepEqual(posts(), ["POST /new", "POST /late"]);
});

test("one that has gone does nothing", async () => {
  await perform('<button post="/gone"/>');
  assert.equal(app.untilDue(app.visibleScreen!), undefined);
  later(30);
  await due();
  assert.deepEqual(posts(), ["POST /gone"]);
});

test("one on a closed screen does nothing, and one under another screen waits", async () => {
  const home = app.visibleScreen!;
  await perform('<button get="/other"/>');
  later(30);
  assert.equal(app.untilDue(home), undefined);
  await app.runDue(home);
  assert.deepEqual(posts(), []);
  await app.setPath([], app.baseLayer!);
  assert.equal(app.untilDue(home), 0);
  await due();
  assert.deepEqual(posts(), ["POST /late"]);

  server.on("GET /other", '<screen title="Other"><text post="/late" trigger="after 20s"/></screen>');
  await perform('<button get="/other"/>');
  const other = app.visibleScreen!;
  await app.setPath([], app.baseLayer!);
  later(30);
  await app.runDue(other);
  assert.equal(posts().length, 1);
});

test("a fallback counts only where it is drawn", async () => {
  server.on("GET /other", '<screen><known><fallback><text post="/a" trigger="after 5s"/></fallback></known><odd><fallback><text post="/b" trigger="after 5s"/></fallback></odd></screen>');
  await perform('<button get="/other"/>');
  later(5);
  await due();
  assert.deepEqual(posts(), ["POST /b"]);
});

test("the words of the trigger", () => {
  const element = (trigger: string) => HyperElement.parse(`<text get="/a" trigger="${trigger}"/>`);
  assert.equal(element("after 20s").trigger, "after");
  assert.equal(element("after 1.5s").isTappable, false);
  for (const odd of ["after", "after 20", "after 0.1s", "after -5s"]) assert.equal(element(odd).trigger, undefined);
});

test("its screen runs it, also on a slot, and not while the page is hidden", async () => {
  mock.timers.reset();
  mock.timers.enable({ apis: ["Date", "setTimeout"], now: 1_000_000 });
  const settled = async () => {
    for (let i = 0; i < 20; i++) await new Promise(setImmediate);
  };
  const visibility = (isHidden: boolean) => {
    Object.defineProperty(document, "hidden", { value: isHidden, configurable: true });
    document.dispatchEvent(new Event("visibilitychange"));
  };
  server.on("GET /home", '<screen title="Home"><slot id="s" post="/late" trigger="after 20s" target="this"/></screen>').on("POST /late", "<text>There</text>");
  const host = document.getElementById("app")!;
  const stop = mount(host, { registry: new Registry(), transport: server.send });
  await settled();
  later(19);
  await settled();
  assert.deepEqual(posts(), []);
  visibility(true);
  later(30);
  await settled();
  assert.deepEqual(posts(), []);
  visibility(false);
  later(0);
  await settled();
  assert.deepEqual(posts(), ["POST /late"]);
  assert.match(host.textContent!, /There/);
  later(100);
  await settled();
  assert.equal(posts().length, 1);
  stop();
});

test("a countdown sends its request once at zero", async () => {
  server.on("GET /other", '<screen><countdown id="c" seconds="90" post="/late"/></screen>')
    .on("POST /more", '<update target="#c" seconds="120"/>');
  await perform('<button get="/other"/>');
  const countdown = app.visibleScreen!.content!.first((element) => element.tag === "countdown")!;
  const left = () => secondsLeft(app.visibleScreen!.timers.get(countdown.uid)!.at - Date.now());
  assert.equal(countdown.isTappable, false);
  later(60);
  assert.equal(left(), 30);
  // More time from the server.
  await perform('<button post="/more"/>');
  later(119);
  await due();
  assert.deepEqual(posts(), ["POST /more"]);
  // Also if the app was away far longer.
  later(5000);
  assert.equal(left(), 0);
  await due();
  await due();
  assert.deepEqual(posts(), ["POST /more", "POST /late"]);
});

test("the words of a countdown", () => {
  const times = [-3000, 0, 400, 1000, 59_200, 90_000, 3_723_000].map(secondsLeft);
  assert.deepEqual(times.map(clockText), ["0:00", "0:00", "0:01", "0:01", "1:00", "1:30", "1:02:03"]);
  assert.deepEqual(times.map((time) => spokenTime(time, english)), [
    "0 seconds", "0 seconds", "1 second", "1 second", "1 minute", "1 minute 30 seconds", "1 hour 2 minutes",
  ]);
  for (const odd of ["", "soon", "-1", "NaN"]) assert.equal(delayOf(HyperElement.parse(`<countdown seconds="${odd}"/>`)), undefined);
});

test("a countdown shows the time, right again after a while away", async () => {
  mock.timers.reset();
  mock.timers.enable({ apis: ["Date", "setTimeout"], now: 1_000_000 });
  const settled = async () => {
    for (let i = 0; i < 20; i++) await new Promise(setImmediate);
  };
  server.on("GET /home", '<screen title="Home"><countdown seconds="90" label="Booked for" post="/late"/><countdown seconds="30" total="60" style="bar" tone="danger"/></screen>');
  const host = document.getElementById("app")!;
  const stop = mount(host, { registry: new Registry(), transport: server.send });
  await settled();
  const [text, bar] = [...host.querySelectorAll<HTMLElement>("[role=timer]")] as [HTMLElement, HTMLElement];
  const width = () => bar.querySelector<HTMLElement>(".h-progress-value")!.style.width;
  assert.equal(text.textContent, "1:30");
  assert.equal(width(), "50%");
  later(1);
  assert.equal(text.textContent, "1:29");
  assert.equal(text.getAttribute("aria-label"), "Booked for: 1 minute 29 seconds");
  assert.equal(host.querySelector("[aria-live] [role=timer]"), null);
  // Its timers stood still, but time did not.
  mock.timers.setTime(1_000_000 + 80_000);
  document.dispatchEvent(new Event("visibilitychange"));
  assert.equal(text.textContent, "0:10");
  assert.equal(width(), "0%");
  later(10);
  await settled();
  assert.equal(text.textContent, "0:00");
  assert.deepEqual(posts(), ["POST /late"]);
  stop();
});
