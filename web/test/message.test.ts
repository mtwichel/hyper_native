import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { parseMessage } from "../src/core/message.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;

beforeEach(() => {
  server = new FakeServer()
    .on("GET /", '<app href="/home"/>')
    .on("GET /home", '<screen title="Home"><button label="Open" get="/sheet" open="sheet"/></screen>')
    .on("GET /sheet", '<screen title="Sheet"><button label="Send" post="/send"/></screen>')
    .on("GET /done", '<screen title="Done"/>');
});
afterEach(() => stop());

async function open() {
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
const buttons = () => [...host.querySelectorAll<HTMLElement>("button")].filter((each) => !each.closest("[hidden], [inert]"));
async function click(label: string) {
  (buttons().findLast((each) => each.textContent === label) ?? assert.fail(`No ${label}`)).click();
  await wait(20);
}
const toasts = () => [...host.querySelectorAll<HTMLElement>(".h-toast")];

test("a message has text in any script, and maybe a tone", () => {
  assert.deepEqual(parseMessage("success Caf%C3%A9%20%F0%9F%8E%89%0A100%25"), { text: "Café 🎉\n100%", tone: "success" });
  assert.deepEqual(parseMessage("Invitation%20sent"), { text: "Invitation sent", tone: undefined });
  assert.deepEqual(parseMessage("success"), { text: "success", tone: undefined });
  assert.deepEqual(parseMessage("50% off"), { text: "50% off", tone: undefined });
  for (const header of [null, "", " "]) assert.equal(parseMessage(header), undefined);
});

test("a message shows after its sheet has closed and another screen has opened", async () => {
  server.on("POST /send", "", { status: 204, "nav-close": "sheet", "nav-open": "push /done", "nav-message": "success Invitation%20sent" });
  await open();
  await click("Open");
  await click("Send");
  assert.equal(host.querySelectorAll("dialog").length, 0);
  assert.equal(host.querySelectorAll("h1")[1].textContent, "Done");
  const [toast] = toasts();
  assert.equal(toast.textContent, "Invitation sent");
  assert.equal(toast.getAttribute("role"), "alert");
  assert.ok(toast.classList.contains("h-toast-success"));
  assert.ok(!toast.closest("[inert]"));
});

test("a refusal without markup shows its message in the sheet, instead of a general error", async () => {
  server.on("POST /send", "", { status: 409, "nav-message": "danger Already%20invited" });
  await open();
  await click("Open");
  await click("Send");
  assert.deepEqual(toasts().map((toast) => toast.textContent), ["Already invited"]);
  assert.ok(toasts()[0].closest("dialog"));
});

test("navigation works on an error status", async () => {
  server.on("POST /send", "", { status: 410, "nav-close": "sheet", "nav-open": "push /done" });
  await open();
  await click("Open");
  await click("Send");
  assert.equal(location.pathname, "/done");
  assert.equal(toasts().length, 0);
});

test("a message goes along with a new app", async () => {
  server.on("POST /send", '<app href="/done"/>', { "nav-message": "Welcome" });
  await open();
  await click("Open");
  await click("Send");
  assert.deepEqual(toasts().map((toast) => toast.textContent), ["Welcome"]);
});

test("a question can have a title, a message and a named button", async () => {
  server.on("GET /home", '<screen title="Home"><button label="Remove" post="/send" confirm-title="Remove Zoë?" confirm="She loses access." confirm-label="Remove Zoë"/></screen>')
    .on("POST /send", "", { status: 204 });
  await open();
  await click("Remove");
  const dialog = host.querySelector("dialog")!;
  const named = (attribute: string) => document.getElementById(dialog.getAttribute(attribute)!)!.textContent;
  assert.equal(named("aria-labelledby"), "Remove Zoë?");
  assert.equal(named("aria-describedby"), "She loses access.");
  assert.ok(!server.requests.includes("POST /send"));
  await click("Remove Zoë");
  assert.ok(server.requests.includes("POST /send"));
});
