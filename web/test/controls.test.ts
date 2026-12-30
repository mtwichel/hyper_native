import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// What lets a control leave the app, on everything that can be one.
const kinds: Record<string, (attributes: string) => string> = {
  link: (attributes) => `<text>See <link ${attributes}>this</link></text>`,
  card: (attributes) => `<card ${attributes}><text>this</text></card>`,
  banner: (attributes) => `<banner title="this" ${attributes}/>`,
  chip: (attributes) => `<chip ${attributes}>this</chip>`,
  item: (attributes) => `<item title="this" ${attributes}/>`,
};
const host = document.getElementById("app")!;
let stop = () => {};
afterEach(() => stop());

async function show(xml: string) {
  stop();
  const server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${xml}</screen>`);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, schemes: ["mailto", "javascript"] });
  await wait(20);
  const control = host.querySelector<HTMLElement>(".h-body a, .h-body [role=button], .h-body button");
  return { server, control, tap: async () => (control?.click(), await wait(20)) };
}

for (const [name, make] of Object.entries(kinds)) {
  test(`a ${name} links only to allowed schemes`, async () => {
    const href = async (address: string) => (await show(make(`get="${address}" open="browser"`))).control?.getAttribute("href") ?? null;
    assert.equal(await href("https://a.test/"), "https://a.test/");
    assert.equal(await href("mailto:a@b.test"), "mailto:a@b.test");
    for (const address of ["javascript:alert(1)", "JAVA&#10;SCRIPT:alert(1)", " data:text/html,x", "tel:1"]) assert.equal(await href(address), null, address);
  });

  test(`a ${name} can share, copy and open a page to sign in`, async () => {
    const copied: string[] = [];
    Object.defineProperty(navigator, "clipboard", { value: { writeText: async (text: string) => void copied.push(text) }, configurable: true });
    for (const attribute of ["share", "copy"]) await (await show(make(`${attribute}="K7"`))).tap();
    assert.deepEqual(copied, ["K7", "K7"]);
    assert.equal(host.querySelector(".h-toast")?.textContent, "Copied");

    // Not a link, since a new tab could not come back. An address without a state goes nowhere.
    const { control, server, tap } = await show(make('get="https://id.test/" open="auth" callback="/callback"'));
    assert.ok(control);
    assert.equal(control.getAttribute("href"), null);
    await tap();
    assert.deepEqual(server.requests, ["GET /", "GET /home"]);
  });
}
