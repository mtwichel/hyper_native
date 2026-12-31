import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// What a user sees of forms. Their rules are in forms.test.ts.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => void (server = new FakeServer().on("GET /", '<app href="/home"/>')));
afterEach(() => {
  stop();
  sessionStorage.clear();
});

async function open(screen: string) {
  server.on("GET /home", screen);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}

test("a hidden value takes no space", async () => {
  await open('<screen><form><list><hidden name="id" value="7"/><text-field name="name" label="Name"/></list></form></screen>');
  assert.equal(host.querySelectorAll("li").length, 1);
  assert.equal(host.querySelectorAll(".h-group").length, 1);
});

const title = () => [...host.querySelectorAll("h1")].filter((each) => !each.closest("[inert]")).at(-1)?.textContent;
const click = async (label: string) => {
  [...host.querySelectorAll("button")].findLast((each) => !each.closest("[inert]") && each.textContent?.includes(label))!.click();
  await wait(20);
};
function type(value: string) {
  const input = [...host.querySelectorAll<HTMLInputElement>("input.h-input")].at(-1)!;
  input.value = value;
  input.dispatchEvent(new Event("input"));
}
const isAsking = () => host.querySelector(".h-alert")?.textContent?.includes("Discard changes?") ?? false;
/** Going back in the browser's history takes as long as it takes. */
const until = async (isTrue: () => boolean) => {
  for (let tries = 0; tries < 200 && !isTrue(); tries++) await wait(10);
};
const isHeld = () => !dispatchEvent(new Event("beforeunload", { cancelable: true }));

test("the browser's back button asks before it closes a form with changes", async () => {
  server.on("GET /edit", '<screen title="Edit"><form guard="Discard changes?"><text-field name="a"/></form></screen>');
  await open('<screen title="Home"><button label="Edit" get="/edit" open="sheet"/></screen>');
  await click("Edit");
  assert.equal(isHeld(), false);
  type("x");
  assert.equal(isHeld(), true);
  history.back();
  await until(() => isAsking() && location.pathname === "/edit");
  assert.ok(isAsking());
  assert.equal(title(), "Edit");
  assert.equal(location.pathname, "/edit");
  await click("Cancel");
  assert.equal(title(), "Edit");
  history.back();
  await until(() => isAsking() && location.pathname === "/edit");
  await click("Discard");
  await until(() => title() === "Home" && location.pathname === "/home");
  assert.equal(title(), "Home");
  assert.equal(location.pathname, "/home");
  assert.equal(isHeld(), false);
});

test("Escape asks before it closes a sheet with changes", async () => {
  server.on("GET /edit", '<screen title="Edit"><form guard="Discard changes?"><text-field name="a"/></form></screen>');
  await open('<screen title="Home"><button label="Edit" get="/edit" open="sheet"/></screen>');
  await click("Edit");
  type("x");
  host.querySelector("dialog.h-sheet")!.dispatchEvent(new Event("cancel", { cancelable: true }));
  await wait(20);
  assert.ok(isAsking());
  assert.equal(title(), "Edit");
});
