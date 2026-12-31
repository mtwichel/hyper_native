import { page } from "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// video_test.dart checks the same.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const find = <T extends HTMLElement>(selector: string) => host.querySelector<T>(selector) ?? assert.fail(`No ${selector}`);
const player = () => find<HTMLVideoElement>(".h-video video");

// What jsdom does not have: a player, and a view of the page.
const playing = new WeakSet<Element>();
const { prototype } = page.window.HTMLMediaElement;
Object.defineProperty(prototype, "paused", { get() { return !playing.has(this); } });
prototype.play = async function () { playing.add(this); };
prototype.pause = function () { playing.delete(this); };
prototype.load = () => {};
let look: (ratio: number) => void;
globalThis.IntersectionObserver = class {
  constructor(tell: (entries: { intersectionRatio: number }[]) => void) {
    look = (intersectionRatio) => tell([{ intersectionRatio }]);
  }
  observe() {}
  disconnect() {}
} as never;

async function open(content: string) {
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${content}</screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
beforeEach(() => {
  history.replaceState(null, "", "/");
  server = new FakeServer();
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("a video waits for the user, and loads nothing while it has a poster", async () => {
  await open('<video src="/a.mp4" poster="/a.png" label="A" ratio="2" shape="rounded" fit="cover"/>');
  look(1);
  const box = find(".h-video");
  assert.deepEqual([player().paused, player().controls, player().muted, player().preload], [true, true, false, "none"]);
  assert.deepEqual([player().src, player().poster], ["http://shop.test/a.mp4", "http://shop.test/a.png"]);
  assert.equal(player().getAttribute("aria-label"), "A");
  assert.equal(parseFloat(box.style.aspectRatio), 2);
  assert.ok(box.classList.contains("h-rounded") && box.classList.contains("h-filled"));
  // That is what a screen over everything has, with its size.
  assert.ok(!box.classList.contains("h-cover"));
});

test("one that starts by itself has no sound, and plays only in view", async () => {
  await open('<video src="/a.mp4" autoplay="true" loop="true"/>');
  assert.deepEqual([player().muted, player().loop, player().paused], [true, true, true]);
  look(1);
  assert.equal(player().paused, false);
  look(0.1);
  assert.equal(player().paused, true);
  look(1);
  assert.equal(player().paused, false);
  // The user paused it.
  player().pause();
  look(0);
  look(1);
  assert.equal(player().paused, true);
});

test("one that the user started pauses out of view, and stays so", async () => {
  await open('<video src="/a.mp4"/>');
  look(1);
  await player().play();
  look(0);
  look(1);
  assert.equal(player().paused, true);
});

test("one that is full screen on an iPhone plays on", async () => {
  await open('<video src="/a.mp4"/>');
  look(1);
  Object.assign(player(), { webkitPresentationMode: "fullscreen" });
  await player().play();
  look(0);
  assert.equal(player().paused, false);
  Object.assign(player(), { webkitPresentationMode: "inline" });
  look(0);
  assert.equal(player().paused, true);
});

test("a sheet pauses what is under it", async () => {
  server.on("GET /more", '<screen title="More"><button id="done" label="Done" close="sheet"/></screen>');
  await open('<video src="/a.mp4" autoplay="true"/><button id="more" label="More" get="/more" open="sheet"/>');
  look(1);
  const video = player();
  find(".h-button.h-plain:not([title])").click();
  await wait(30);
  assert.equal(video.paused, true);
  find(".h-sheet .h-body .h-button").click();
  await wait(30);
  assert.equal(video.paused, false);
});

test("it plays on when anything but its address changes", async () => {
  server.on("POST /label", '<response><update target="#v" label="B"/></response>').on("POST /other", '<response><update target="#v" src="/b.mp4"/></response>');
  await open('<video id="v" src="/a.mp4" label="A" autoplay="true"/><button label="One" post="/label"/><button label="Two" post="/other"/>');
  look(1);
  const video = player();
  const buttons = [...host.querySelectorAll<HTMLElement>(".h-body .h-button")];
  buttons[0].click();
  await wait(30);
  assert.deepEqual([player() === video, video.getAttribute("aria-label"), video.paused], [true, "B", false]);
  buttons[1].click();
  await wait(30);
  assert.equal(player().src, "http://shop.test/b.mp4");
});

test("with a request it has no controls, and a tap sends that", async () => {
  server.on("GET /film", '<screen title="Film"/>');
  await open('<video src="/a.mp4" label="A" get="/film"/>');
  assert.equal(player().controls, false);
  player().click();
  await wait(30);
  assert.equal(location.pathname, "/film");
});

test("in a card its controls are its own, and without them the card gets the taps", async () => {
  await open('<card get="/film"><video src="/a.mp4" label="A"/></card>');
  assert.ok(find(".h-split video").hasAttribute("data-control"));
  stop();
  await open('<card get="/film"><video src="/a.mp4" label="A" controls="none"/></card>');
  assert.equal(host.querySelectorAll(".h-split").length, 0);
});

test("one that can't be loaded says so", async () => {
  await open('<video src="file:///etc/hosts"/>');
  assert.ok(find(".h-video").classList.contains("h-failed"));
  assert.equal(player().getAttribute("src"), null);
});
