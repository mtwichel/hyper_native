import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// Built-in pictures, and what shows when there is none. BuiltInImageTests.swift and built_in_image_test.dart have the same.

const host = document.getElementById("app")!;
let stop = () => {};
afterEach(() => stop());

async function show(xml: string) {
  const server = new FakeServer();
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${xml}</screen>`);
  history.replaceState(null, "", "/");
  const registry = new Registry().image("logo", "/_web/logo.png").image("gone", "/_web/gone.png");
  const warnings: string[] = [];
  console.warn = (message: string) => void warnings.push(message);
  stop = mount(host, { registry, transport: server.send, isDebug: true });
  await wait(20);
  return { warnings, all: (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)] };
}

test("a built-in picture comes before an address, and an unknown one is reported", async () => {
  const { all, warnings } = await show('<image asset="logo" src="/a.png"/><image asset="nope" src="/a.png"/><image asset="never"/>');
  const images = all(".h-image");
  assert.deepEqual(images.map((image) => image.querySelector("img")!.getAttribute("src")), ["/_web/logo.png", "http://shop.test/a.png", null]);
  assert.deepEqual(images.map((image) => image.classList.contains("h-failed")), [false, false, true]);
  assert.deepEqual(warnings, ["nope", "never"].map((name) => `HyperNative: No picture is registered as "${name}", for the asset of <image>.`));
});

test("an image says what shows when it can't be loaded, at the same size", async () => {
  const { all } = await show('<image src="/a.png" ratio="2" shape="rounded" fallback-asset="gone" fallback-icon="bag"/><image src="/a.png" fallback-icon="bag"/><image src="/a.png"/>');
  const images = all(".h-image");
  const before = images.map((image) => image.style.cssText);
  for (const image of images) image.querySelector("img")!.dispatchEvent(new Event("error"));
  assert.deepEqual(images.map((image) => image.style.cssText), before);
  assert.ok(images[0].classList.contains("h-rounded") && images[0].classList.contains("h-failed"));
  assert.equal(images[0].querySelector("img.h-stand-in")?.getAttribute("src"), "/_web/gone.png");
  const paths = images.slice(1).map((image) => image.querySelector("svg.h-stand-in path")!.getAttribute("d"));
  const bag = new Registry().iconNamed("bag")!.querySelector("path")!.getAttribute("d");
  assert.deepEqual([paths[0] === bag, paths[1] === bag], [true, false]);
});

test("an avatar has both", async () => {
  const { all } = await show('<avatar name="Ada" asset="logo"/><avatar name="Bo" src="/b.png" fallback-asset="gone"/><avatar name="Cy" fallback-icon="person"/><avatar name="Di" src="/d.png"/>');
  const [ada, bo, cy, di] = all(".h-avatar");
  ada.querySelector("img")!.dispatchEvent(new Event("load"));
  assert.equal(ada.innerHTML.includes("/_web/logo.png") && ada.textContent, "");
  assert.equal(bo.textContent, "B");
  for (const each of [bo, di]) each.querySelector("img")!.dispatchEvent(new Event("error"));
  assert.equal(bo.querySelector("img")?.getAttribute("src"), "/_web/gone.png");
  assert.deepEqual([bo.textContent, cy.textContent, cy.querySelectorAll("svg").length, di.textContent], ["", "", 1, "D"]);
});
