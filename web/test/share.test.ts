import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

const host = document.getElementById("app")!;
let server: FakeServer;
let stop = () => {};
let copied: string[];
let shared: unknown[];
const set = (values: { share?: unknown; clipboard?: unknown }) => {
  for (const name of ["share", "clipboard"] as const) Object.defineProperty(navigator, name, { value: values[name], configurable: true });
};
const clipboard = { writeText: async (text: string) => void copied.push(text) };

beforeEach(async () => {
  copied = [];
  shared = [];
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">
    <toolbar><button placement="secondary" label="Copy code" copy="K7"/></toolbar>
    <item title="Share it" share="https://a.test/7"/><button label="Invite" share="Come along"/>
    <button label="Copy it" copy="Zoë"/>
    <button label="All" share="Come along" share-url="https://a.test/7" share-subject="Lunch"/>
    <button label="Link" share-url="7?a=b"/><button label="Bad" share="Text" share-url="mailto:a@b.test"/>
    <button label="Worse" share-url="javascript:alert(1)"/></screen>`);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send });
  await wait(20);
});
afterEach(() => {
  assert.deepEqual(server.requests, ["GET /", "GET /home"]);
  stop();
  set({});
});

async function click(label: string) {
  [...host.querySelectorAll<HTMLElement>("button, [role=button]")].findLast((each) => (each.getAttribute("aria-label") ?? each.textContent)?.includes(label))!.click();
  await wait(20);
}
const toast = () => host.querySelector(".h-toast")?.textContent;

test("share opens the system's share sheet", async () => {
  set({ share: async (data: unknown) => void shared.push(data), clipboard });
  await click("Share it");
  await click("Invite");
  assert.deepEqual(shared, [{ url: "https://a.test/7" }, { text: "Come along" }]);
  assert.equal(toast(), undefined);
});

test("share copies where there is no share sheet, or where it is refused", async () => {
  set({ clipboard });
  await click("Share it");
  assert.equal(toast(), "Copied");
  set({ share: async () => Promise.reject(new DOMException("No", "NotAllowedError")), clipboard });
  await click("Invite");
  assert.deepEqual(copied, ["https://a.test/7", "Come along"]);
});

test("an address and a subject are shared with the text", async () => {
  set({ share: async (data: unknown) => void shared.push(data), clipboard });
  for (const label of ["All", "Link", "Bad", "Worse"]) await click(label);
  assert.deepEqual(shared, [
    { title: "Lunch", text: "Come along", url: "https://a.test/7" }, { url: "http://shop.test/7?a=b" }, { text: "Text" },
  ]);
  set({ clipboard });
  for (const label of ["All", "Link", "Bad", "Worse"]) await click(label);
  assert.deepEqual(copied, ["Come along\nhttps://a.test/7", "http://shop.test/7?a=b", "Text"]);
});

test("a share sheet that the user closes copies nothing", async () => {
  set({ share: async () => Promise.reject(new DOMException("Closed", "AbortError")), clipboard });
  await click("Share it");
  assert.deepEqual(copied, []);
  assert.equal(toast(), undefined);
});

test("copy works on a button and in a menu, and says so", async () => {
  set({ clipboard });
  await click("Copy it");
  assert.equal(toast(), "Copied");
  await click("More");
  await click("Copy code");
  assert.deepEqual(copied, ["Zoë", "K7"]);
});

test("copy has another way without https, and says if it did not work", async () => {
  await click("Copy it");
  assert.equal(toast(), "Couldn't copy this.");
  document.execCommand = () => {
    copied.push((document.activeElement as HTMLTextAreaElement).value);
    return true;
  };
  await click("Copy it");
  assert.deepEqual(copied, ["Zoë"]);
  assert.equal(toast(), "Copied");
  assert.equal(document.querySelector("textarea"), null);
});
