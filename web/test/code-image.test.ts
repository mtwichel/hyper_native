import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { BinaryBitmap, HybridBinarizer, MultiFormatReader, RGBLuminanceSource } from "@zxing/library";
import { codeOf } from "../src/core/codes.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// QR codes and barcodes, read back from what is drawn. CodeImageTests.swift, CodeImageTest.kt and code_image_test.dart have the same.

const host = document.getElementById("app")!;
let stop = () => {};
afterEach(() => stop());

async function show(xml: string, isDebug = true) {
  const server = new FakeServer();
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${xml}</screen>`);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug });
  await wait(20);
}

/** Reads the path of the drawing as a scanner would, with everything that it doesn't fill in white. */
function scan(svg: Element) {
  const scale = 4;
  const [left, top, columns, rows] = svg.getAttribute("viewBox")!.split(" ").map(Number);
  const isBarcode = rows === 1;
  const [width, height] = [columns * scale, isBarcode ? 80 : rows * scale];
  const pixels = new Uint8ClampedArray(width * height).fill(255);
  for (const [, x, y, length] of svg.querySelector("path")!.getAttribute("d")!.matchAll(/M(\d+),(\d+)h(\d+)v1h-\d+z/g)) {
    for (let row = isBarcode ? 0 : (Number(y) - top) * scale; row < (isBarcode ? height : (Number(y) - top + 1) * scale); row++) {
      const start = row * width + (Number(x) - left) * scale;
      pixels.fill(0, start, start + Number(length) * scale);
    }
  }
  return new MultiFormatReader().decode(new BinaryBitmap(new HybridBinarizer(new RGBLuminanceSource(pixels, width, height)))).getText();
}

/** Long enough for a large code, and without the repeats that look like its corners. */
const long = Array.from({ length: 300 }, (_, i) => String.fromCharCode(97 + ((i * i * 7 + i) % 25))).join("");
const escape = (text: string) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;");

test("a QR code can be read back", async () => {
  for (const value of ["1", "https://shop.test/gift/7?a=1&b=2", "Größe 山 👩‍🚀", long]) {
    await show(`<code-image value="${escape(value)}" label="Gift card"/>`);
    assert.equal(scan(host.querySelector(".h-code-qr svg")!), value);
    stop();
  }
});

test("a barcode can be read back", async () => {
  for (const value of ["7", "123", "1234567890", "Gift-123456", "a1234567b", "12345", "~ }{|\"<"]) {
    await show(`<code-image kind="code-128" value="${escape(value)}"/>`);
    assert.equal(scan(host.querySelector(".h-code-code-128 svg")!), value);
    stop();
  }
});

test("codes are the ones that other encoders make", () => {
  const rows = (value: string) => codeOf("qr", value)!.map((row) => parseInt(row.map(Number).join(""), 2).toString(16).padStart(6, "0")).join(" ");
  assert.equal(rows("HYPER"), "1fc67f 105f41 17485d 17485d 17515d 104541 1fd57f 000b00 154612 0f244c 0a4d1f 101c42 1ff55c 0012aa 1fcae7 1047b0 1752e7 174462 17591d 104c72 1fdd5f");
  assert.equal(codeOf("code-128", "Gift-123456")![0].map(Number).join(""),
    "11010010000110100010001000011010010110000100100111101001001101110010111011110101100111001000101100011100010110111100100101100011101011");
});

test("a value that doesn't fit gives nothing", () => {
  assert.equal(codeOf("qr", "x".repeat(2331))?.length, 177);
  for (const [kind, value] of [["qr", ""], ["qr", "x".repeat(2332)], ["code-128", "é"], ["code-128", "x".repeat(81)], ["aztec", "x"]]) {
    assert.equal(codeOf(kind, value), undefined);
  }
});

test("its label is read, and a debug build says what it can't draw", async () => {
  await show('<code-image value="A" label="Gift card"/><code-image value="A"/><code-image kind="code-128" value="é"/>');
  assert.deepEqual([...host.querySelectorAll("[role=img]")].map((code) => code.getAttribute("aria-label")), ["Gift card", "QR code"]);
  assert.equal(host.querySelector(".h-unknown")?.textContent, "<code-image> can't draw its value as code-128");
  stop();
  await show('<code-image kind="code-128" value="é"/>', false);
  assert.equal(host.querySelector(".h-body")?.textContent, "");
});
