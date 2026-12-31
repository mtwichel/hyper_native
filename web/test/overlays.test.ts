import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperElement } from "../src/core/element.ts";
import { mount, Registry } from "../src/index.ts";
import { badgesIn, corners, percentOf, pictureLabel, progressBar } from "../src/ui/overlays.ts";
import { FakeServer } from "./fake-server.ts";

// What is on top of an image. OverlayTests.swift, OverlaysTest.kt and overlays_test.dart have the same.

const image = (xml: string, attributes = "") => HyperElement.parse(`<image src="/a.png" ${attributes}>${xml}</image>`);
let stop = () => {};
afterEach(() => stop());

test("a badge is in the corner it names", () => {
  const element = image('<badge>a</badge><badge corner="top-leading">b</badge><slot id="s"><badge corner="top-leading">c</badge></slot><badge corner="middle">d</badge>');
  assert.deepEqual(corners.map((corner) => badgesIn(corner, element).map((badge) => badge.text)), [["b", "c"], [], [], ["a", "d"]]);
});

test("a progress bar needs a value and a lower edge", () => {
  assert.equal(percentOf(progressBar(image('<progress/><progress value="1.5"/>'))!), 100);
  assert.equal(progressBar(image("<progress/>")), undefined);
  assert.equal(progressBar(image('<progress value="0.5"/>', 'shape="circle"')), undefined);
});

test("all of it is read as one thing", () => {
  const overlays = '<badge>12:34</badge><progress value="0.404"/>';
  assert.equal(pictureLabel(image(overlays, 'label="Lisbon"')), "Lisbon, 12:34, 40%");
  assert.equal(pictureLabel(image(overlays)), "12:34, 40%");
  assert.equal(pictureLabel(image("", 'label="Lisbon"')), "Lisbon");
  assert.equal(pictureLabel(image("")), undefined);
});

test("they are on the picture, and the server can change them", async () => {
  const server = new FakeServer();
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">
    <card get="/x"><image src="/a.png" label="A"><badge id="b" tone="accent">Live</badge><progress value="0.4"/></image><button label="Go" post="/go"/></card>
    <image src="/b.png"/></screen>`)
    .on("POST /go", '<response><update target="#b"><badge id="b" corner="top-leading">Over</badge></update></response>');
  history.replaceState(null, "", "/");
  const host = document.getElementById("app")!;
  stop = mount(host, { registry: new Registry(), transport: server.send });
  await wait(20);
  const [a, b] = host.querySelectorAll<HTMLElement>(".h-image");
  assert.equal(a.querySelector('[data-overlay=bottom-trailing] .h-tone-accent')?.textContent, "Live");
  assert.equal(a.querySelector<HTMLElement>("[data-overlay=progress] .h-progress-value")?.style.width, "40%");
  assert.equal(a.querySelectorAll("[data-overlay]:not([aria-hidden=true])").length, 0);
  assert.equal(host.querySelector(".h-behind")?.getAttribute("aria-label"), "A, Live, 40%");
  assert.equal(b.querySelector("[data-overlay]"), null);
  host.querySelector<HTMLElement>(".h-card .h-button")!.click();
  await wait(20);
  assert.equal(a.querySelector("[data-overlay=bottom-trailing]"), null);
  assert.equal(a.querySelector("[data-overlay=top-leading]")?.textContent, "Over");
  assert.equal(a.querySelector("img")!.alt, "A, Over, 40%");
});
