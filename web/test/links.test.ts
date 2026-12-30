import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { Schemes } from "../src/core/links.ts";
import { FakeServer } from "./fake-server.ts";

const base = new URL("http://shop.test/menu/");

test("http and https always open, and other schemes only if the app lists them", () => {
  const none = new Schemes();
  assert.equal(none.resolve("https://a.test/", base)?.href, "https://a.test/");
  assert.equal(none.resolve("HTTP://a.test/", base)?.href, "http://a.test/");
  assert.equal(none.resolve("help.pdf", base)?.href, "http://shop.test/menu/help.pdf");
  assert.equal(none.resolve("mailto:a@b.test", base), undefined);
  const some = new Schemes(["MailTo", "webcal://", "sms:"]);
  assert.equal(some.resolve("mailto:a@b.test?subject=Hi there", base)?.protocol, "mailto:");
  assert.equal(some.resolve("WEBCAL://a.test/c.ics", base)?.href, "webcal://a.test/c.ics");
  assert.equal(some.resolve("sms:+15550100", base)?.href, "sms:+15550100");
  assert.equal(some.resolve("tel:+15550100", base), undefined);
});

test("no setting allows a scheme that runs code", () => {
  const spellings = ["javascript", "JavaScript", "javascript:", " javascript ", "java\nscript", "java\tscript:", "\u0000javascript", "java script"];
  const never = ["data", "vbscript", "blob", "file", "DATA:", "VBScript", "Blob:", "FILE://"];
  const schemes = new Schemes([...spellings, ...never, "javascript%3A", "*", ""]);
  const addresses = [
    "javascript:alert(1)", "JAVASCRIPT:alert(1)", "JaVaScRiPt:alert(1)", " javascript:alert(1)", "\u0001javascript:alert(1)",
    "java\nscript:alert(1)", "java\tscript:alert(1)", "java\r\nscript:alert(1)", "javascript\n:alert(1)", "\n\tjavascript:alert(1)",
    "javascript://shop.test/%0Aalert(1)", "data:text/html,<script>alert(1)</script>", "da\tta:text/html,x", "DATA:text/html,x",
    "vbscript:msgbox(1)", "VbScript:msgbox(1)", "blob:http://shop.test/1", "Blob:http://shop.test/1", "file:///etc/passwd", "FILE:///etc/passwd", "fi\nle:///x",
  ];
  for (const address of addresses) assert.equal(schemes.resolve(address, base), undefined, JSON.stringify(address));
  // Whatever is read as something else must not turn into one of them.
  for (const address of ["java%73cript:alert(1)", "javascript&colon;alert(1)", "//javascript:alert(1)", "\u00a0javascript:alert(1)"]) {
    assert.match(schemes.resolve(address, base)?.protocol ?? "http:", /^https?:$/, address);
  }
});

let server: FakeServer;
let opened: string[];
let warnings: string[];
const { warn } = console;
beforeEach(() => {
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">
    <button id="mail" get="mailto:a@b.test" open="browser"/><button id="call" get="tel:1" open="browser"/>
    <button id="evil" get="java&#10;script:alert(1)" open="browser"/></screen>`);
  opened = [];
  warnings = [];
  console.warn = (...parts) => void warnings.push(parts.join(" "));
});
afterEach(() => (console.warn = warn));

async function start(isDebug: boolean) {
  const app = new HyperApp({
    home: new URL("http://shop.test/"), transport: server.send, inputs: new Map(), catalogs: [], isDebug,
    schemes: ["mailto", "javascript"],
    openExternally: async (url) => {
      opened.push(url.href);
      return { text: "Nothing can open it" };
    },
  });
  await app.start();
  const tap = (id: string) => app.tap(app.visibleScreen!.content!.first((each) => each.id === id)!, app.visibleScreen!);
  return { app, tap };
}

test("the user is told if nothing can open it", async () => {
  const { app, tap } = await start(false);
  await tap("mail");
  assert.deepEqual(opened, ["mailto:a@b.test"]);
  assert.equal(app.message?.text, "Nothing can open it");
});

test("a scheme that is not allowed does nothing, and is logged only in a debug build", async () => {
  for (const isDebug of [false, true]) {
    warnings = [];
    const { app, tap } = await start(isDebug);
    await tap("call");
    await tap("evil");
    assert.deepEqual(opened, []);
    assert.equal(app.message, undefined);
    assert.equal(warnings.length, isDebug ? 2 : 0);
  }
});
