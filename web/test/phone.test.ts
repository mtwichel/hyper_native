import "./setup.ts";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { digitsOf, formatPhone, sentPhone, shownPhone } from "../src/core/phone.ts";
import { FakeServer } from "./fake-server.ts";

// PhoneTests.swift, PhoneTest.kt and phone_test.dart have the same, with the same cases.
const cases: {
  /** Text with a | at the cursor, how it looks, and what is sent. */
  typed: [country: string, text: string, looks: string, sent: string][];
  /** What the server sent, and how it looks. */
  shown: [country: string, value: string, looks: string][];
} = JSON.parse(readFileSync(new URL("phone-cases.json", import.meta.url), "utf8"));

test("a number is formatted for its country, and sent in one form", () => {
  for (const [country, marked, looks, sent] of cases.typed) {
    const text = marked.replace("|", "");
    const result = formatPhone(text, marked.indexOf("|"), country);
    assert.equal(`${result.text.slice(0, result.cursor)}|${result.text.slice(result.cursor)}`, looks, `${country} ${marked}`);
    assert.equal(sentPhone(text, country), sent, `${country} ${marked}`);
    assert.equal(sentPhone(sent, country), sent, `${country} ${sent} again`);
  }
});

test("a number from the server looks as people in the country write it", () => {
  for (const [country, value, looks] of cases.shown) {
    assert.equal(shownPhone(value, country), looks);
    assert.equal(sentPhone(looks, country), value);
  }
});

test("no edit loses or moves a digit", () => {
  let seed = 7;
  const random = (below: number) => {
    seed = (seed * 48271) % 2147483647;
    return seed % below;
  };
  const pieces = ["0", "1", "2", "5", "7", "9", "44", "+", "+1", " ", "-", "(0)", "a", "555-0123", "\u0665"];
  for (const country of ["US", "GB", "DE", "BR", "JP", "AU", "XX", ""]) {
    let [text, cursor] = ["", 0];
    /** What was typed, never formatted. */
    let plain = "";
    for (let step = 0; step < 500; step++) {
      // Mostly at the cursor, as when typing fast.
      let start = random(4) ? cursor : random(text.length + 1);
      let end = start;
      if (!random(3)) {
        if (random(2)) start = Math.max(0, start - 1);
        else end = Math.min(text.length, start + random(6));
      }
      const added = random(4) ? pieces[random(pieces.length)] : "";
      const [from, to] = [digitsOf(text.slice(0, start)).length, digitsOf(text.slice(0, end)).length];
      plain = digitsOf(plain.slice(0, from)  + added + plain.slice(to));
      const typed = text.slice(0, start) + added + text.slice(end);
      const result = formatPhone(typed, start + added.length, country);
      assert.equal(digitsOf(result.text), plain, `${country} ${typed}`);
      assert.equal(digitsOf(result.text.slice(0, result.cursor)), digitsOf(typed.slice(0, start + added.length)));
      assert.equal(formatPhone(result.text, result.cursor, country).text, result.text);
      ({ text, cursor } = plain.length > 18 ? { text: "", cursor: 0 } : result);
      if (!text) plain = "";
    }
  }
});

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const field = () => host.querySelector("input")!;

async function open(attributes: string) {
  server.on("GET /form", `<screen title="Form"><form id="f" post="/send"><text-field name="p" kind="phone" ${attributes}/></form><button label="Send" submit="f"/></screen>`);
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
/** What a browser does for a key. */
function press(key: string) {
  const input = field();
  let [start, end] = [input.selectionStart!, input.selectionEnd!];
  if (start === end && key === "Backspace") start = Math.max(0, start - 1);
  if (start === end && key === "Delete") end++;
  const inputType = { Backspace: "deleteContentBackward", Delete: "deleteContentForward" }[key];
  input.setRangeText(inputType ? "" : key, start, end, "end");
  const event = new Event("input", { bubbles: true });
  Object.assign(event, { inputType });
  input.dispatchEvent(event);
}
async function send() {
  [...host.querySelectorAll("button")].find((each) => each.textContent === "Send")!.click();
  await wait(20);
  return server.requests.at(-1);
}

beforeEach(() => {
  server = new FakeServer().on("GET /", '<app href="/form"/>').on("POST /send", "", { status: 204 });
  history.replaceState(null, "", "/");
});
afterEach(() => stop());

test("a phone field has the keypad and the user's own number", async () => {
  await open('country="US" max-length="3"');
  const input = field();
  assert.deepEqual([input.type, input.inputMode || input.getAttribute("inputmode"), input.autocomplete], ["tel", "tel", "tel"]);
  assert.ok(!input.hasAttribute("maxlength"));
});

test("typing fast, and editing in the middle", async () => {
  await open('country="US"');
  for (const key of "2125550123") press(key);
  assert.equal(field().value, "(212) 555-0123");
  field().setSelectionRange(7, 7);
  press("9");
  assert.deepEqual([field().value, field().selectionStart], ["(212) 595-50123", 8]);
  press("Backspace");
  assert.deepEqual([field().value, field().selectionStart], ["(212) 555-0123", 7]);
  field().setSelectionRange(6, 6);
  // Over what is between the digits, and then the digit.
  press("Backspace");
  assert.deepEqual([field().value, field().selectionStart], ["(212) 555-0123", 4]);
  press("Delete");
  assert.deepEqual([field().value, field().selectionStart], ["(212) 555-0123", 6]);
  assert.equal(await send(), "POST /send p=%2B12125550123");
  assert.equal(field().value, "(212) 555-0123");
});

test("a number that is already there is sent in the same form", async () => {
  await open('country="GB" value="020 7946 0958"');
  assert.equal(field().value, "020 7946 0958");
  assert.equal(await send(), "POST /send p=%2B442079460958");
});
