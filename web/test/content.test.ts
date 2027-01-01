import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { mount, Registry } from "../src/index.ts";
import { initials } from "../src/ui/avatar.ts";
import { zoomBy } from "../src/ui/image.ts";
import { FakeServer } from "./fake-server.ts";

// Text, pictures and people. content_test.dart checks the same.

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const find = (selector: string) => host.querySelector<HTMLElement>(selector) ?? assert.fail(`No ${selector}`);
const all = (selector: string) => [...host.querySelectorAll<HTMLElement>(selector)];

async function show(xml: string) {
  server.on("GET /", '<app href="/home"/>').on("GET /home", `<screen title="Home">${xml}</screen>`);
  history.replaceState(null, "", "/");
  stop = mount(host, { registry: new Registry(), transport: server.send, isDebug: true });
  await wait(20);
}
async function click(element: HTMLElement) {
  element.click();
  await wait(20);
}

beforeEach(() => {
  server = new FakeServer();
});
afterEach(() => {
  stop();
  sessionStorage.clear();
});

test("lines of text align as the nearest column does", async () => {
  await show('<column align="center"><text>a</text><row><text>b</text></row><column><text>c</text></column><column align="trailing"><text>d</text></column></column>');
  const aligned = all(".h-text").map((text) => text.closest<HTMLElement>(".h-column")!.style.getPropertyValue("--h-align"));
  assert.deepEqual(aligned, ["center", "center", "start", "end"]);
});

test("a sentence can have bold words and links in it", async () => {
  server.on("GET /terms", '<screen title="Terms"/>').on("POST /yes", '<update target="#t"><text id="t">Yes <b>it</b> is</text></update>');
  await show(`<text id="t">
    By <b>continuing</b> you <i>really <b>do</b></i> accept the <link get="/terms">Ter<i>ms</i></link>, <link post="/yes">or not</link> &lt;b&gt; <nope>x</nope>
  </text><text> plain </text>`);
  const [text, plain] = all(".h-text");
  assert.equal(text.textContent, "By continuing you really do accept the Terms, or not <b> x");
  assert.equal(text.querySelectorAll("b").length, 2);
  assert.equal(plain.textContent, "plain");
  const [terms, yes] = text.querySelectorAll<HTMLElement>(".h-tap");
  assert.equal((terms as HTMLAnchorElement).href, "http://shop.test/terms");
  assert.deepEqual([yes.getAttribute("role"), yes.tabIndex], ["button", 0]);
  await click(yes);
  assert.equal(find(".h-text").textContent, "Yes it is");
});

test("marks in text combine, and an unknown one shows its words", async () => {
  await show('<text>Use <code>a <b>b</b></code>, <s>not <link get="/c">c<code>d</code></link></s><link get="/e"><s>e</s></link> <nope>f</nope></text>');
  const text = find(".h-text");
  assert.equal(text.textContent, "Use a b, not cde f");
  assert.deepEqual([...text.querySelectorAll("code")].map((part) => part.textContent), ["a b", "d"]);
  assert.deepEqual([...text.querySelectorAll("s")].map((part) => part.textContent), ["not cd", "e"]);
  assert.equal(text.querySelectorAll("code b, s .h-link code, .h-link s").length, 3);
});

test("a quotation has a bar in front", async () => {
  await show('<text style="quote">Simple <b>is</b> better.</text><text style="new">Plain</text>');
  assert.equal(find("blockquote.h-text-quote").textContent, "Simple is better.");
  assert.equal(find("p.h-text-body").textContent, "Plain");
});

test("a text can have a limit on its lines", async () => {
  await show('<text max-lines="2">Long <b>words</b></text><text max-lines="0">None</text><text max-lines="many">None</text>');
  const [limited, ...others] = all(".h-text");
  assert.equal(limited.textContent, "Long words");
  assert.equal(find(".h-text > .h-lines").style.getPropertyValue("--h-lines"), "2");
  assert.deepEqual(others.map((text) => text.children.length), [0, 0]);
});

test("a button can have an outline", async () => {
  await show('<button label="A" style="outlined"/><button label="B" style="new"/>');
  assert.deepEqual(all(".h-body .h-button").map((button) => button.className), ["h-button h-outlined", "h-button h-plain"]);
});

test("a link in text opens a screen", async () => {
  server.on("GET /terms", '<screen title="Terms"/>');
  await show('<text>The <link get="/terms">Terms</link></text>');
  await click(find(".h-text a"));
  assert.equal(all("h1").at(-1)!.textContent, "Terms");
});

test("an image has a shape, a fit, and a look for each state", async () => {
  await show('<image src="/a.png" label="A" ratio="2" shape="circle" fit="contain"/><image src="/b.png" ratio="2"/><image src="file:///etc/hosts" label="C"/>');
  const [a, b, c] = all(".h-image");
  assert.deepEqual([...a.classList], ["h-image", "h-circle", "h-contain", "h-loading"]);
  assert.deepEqual([a.style.aspectRatio, b.style.aspectRatio].map(parseFloat), [1, 2]);
  a.querySelector("img")!.dispatchEvent(new Event("load"));
  b.querySelector("img")!.dispatchEvent(new Event("error"));
  assert.ok(a.classList.contains("h-loaded") && b.classList.contains("h-failed") && c.classList.contains("h-failed"));
  assert.equal(c.querySelector("img")!.getAttribute("src"), null);
  assert.equal(a.querySelector("img")!.alt, "A");
});

test("an image opens full screen, unless it does something else", async () => {
  server.on("GET /x", '<screen title="X"/>');
  await show('<image src="/a.png" label="A" zoom="true"/><image src="/b.png" zoom="true" get="/x"/>');
  for (const picture of all(".h-image img")) picture.dispatchEvent(new Event("load"));
  const [a, b] = all(".h-image-open");
  assert.deepEqual([a.hidden, b.hidden], [false, true]);
  assert.equal(a.getAttribute("aria-label"), "A");
  await click(a);
  assert.equal(find(".h-zoom img").getAttribute("alt"), "A");
  await click(find(".h-zoom-close"));
  assert.equal(all(".h-zoom").length, 0);
});

test("zooming keeps what is under the fingers there, and the picture on the screen", () => {
  const screen = { width: 100, height: 200 };
  const none = { x: 0, y: 0 };
  const start = { scale: 1, x: 0, y: 0 };
  assert.deepEqual(zoomBy(start, 2, { x: 50, y: 100 }, none, screen), { scale: 2, x: 0, y: 0 });
  assert.deepEqual(zoomBy(start, 2, none, none, screen), { scale: 2, x: 50, y: 100 });
  assert.deepEqual(zoomBy({ scale: 2, x: 0, y: 0 }, 1, none, { x: 900, y: -900 }, screen), { scale: 2, x: 50, y: -100 });
  assert.equal(zoomBy(start, 9, none, none, screen).scale, 5);
});

test("initials come from the first and last word", () => {
  const expected = {
    "Ada Lovelace": "AL", "Ada King  Lovelace": "AL", " ada ": "A", "Zoë": "Z", "élodie du Pont": "ÉP",
    "山田 太郎": "山太", "👩‍🚀 Sally": "👩‍🚀S", "": "", " ": "",
  };
  assert.deepEqual(Object.fromEntries(Object.keys(expected).map((name) => [name, initials(name)])), expected);
});

test("an avatar shows initials without a picture, or when it fails", async () => {
  await show('<avatar name="Ada Lovelace" size="large"/><avatar name="Alan Turing" src="/a.png"/><avatar name="Bo" src="/b.png"/>');
  const [ada, alan, bo] = all(".h-avatar");
  assert.deepEqual([ada.textContent, ada.className, ada.getAttribute("aria-label")], ["AL", "h-avatar h-avatar-large", "Ada Lovelace"]);
  alan.querySelector("img")!.dispatchEvent(new Event("error"));
  bo.querySelector("img")!.dispatchEvent(new Event("load"));
  assert.deepEqual([alan.textContent, alan.querySelector("img"), bo.textContent], ["AT", null, ""]);
});

test("a stack of avatars shows how many more, and is read once", async () => {
  await show('<avatar-stack max="2" get="/people"><avatar name="Ada B"/><avatar name="Cy"/><avatar name="Di"/><avatar name="Ed"/></avatar-stack>');
  const stack = find(".h-avatars");
  assert.deepEqual([...stack.children].map((each) => each.textContent), ["AB", "C", "+2"]);
  assert.equal(stack.getAttribute("aria-label"), "Ada B, Cy, Di, Ed");
  assert.equal(host.querySelectorAll("[aria-label*=Ada]").length, 1);
});

test("cards, banners, chips and rows that wrap", async () => {
  server.on("GET /x", '<screen title="X"/>').on("POST /fix", '<update target="#b" title="Fixed" tone="success" icon=""/>');
  await show(`<card get="/x" padding="4"><text>In a card</text></card>
    <banner id="b" tone="danger" icon="info" title="Broken" message="Sorry"><button label="Fix" post="/fix"/></banner>
    <row wrap="true"><chip tone="success" icon="check">Paid</chip><spacer/><chip post="/fix">Tap</chip><chip tone="x&quot;y">Odd</chip></row>`);
  assert.equal(find(".h-card").style.padding, "4px");
  assert.equal((find(".h-card").parentElement as HTMLAnchorElement).href, "http://shop.test/x");
  assert.ok(find(".h-chip").closest(".h-wrap"));
  assert.deepEqual(all(".h-chip").map((chip) => chip.className), ["h-chip h-tone-success", "h-chip", "h-chip"]);
  assert.equal(all(".h-chip")[1].parentElement!.getAttribute("role"), "button");
  const banner = find(".h-banner");
  assert.match(banner.textContent!, /Broken.*Sorry.*Fix/);
  await click(banner.querySelector("button")!);
  assert.equal(banner.className, "h-banner h-tone-success");
  assert.match(banner.textContent!, /Fixed/);
  assert.equal(banner.querySelector(".h-icon"), null);
});

test("an empty state takes buttons, and a picture in place of its icon", async () => {
  server.on("POST /more", '<update target="#e" title="Changed"/>').on("POST /plain", '<update target="#e"><empty id="e" title="Bare"/></update>');
  await show('<empty id="e" title="None" message="Yet" icon="home"><image id="art" src="/a.png"/><button label="More" post="/more"/><button label="Plain" post="/plain"/></empty>');
  const parts = () => [...find(".h-empty").children].filter((part) => !(part as HTMLElement).hidden);
  assert.deepEqual(parts().map((part) => part.className || part.localName), ["h-empty-part", "h2", "h-muted", "h-empty-part h-empty-actions"]);
  const picture = find(".h-image");
  await click(all(".h-empty .h-button").find((button) => button.textContent === "More")!);
  assert.equal(find(".h-empty h2").textContent, "Changed");
  assert.equal(find(".h-image"), picture);
  await click(all(".h-empty .h-button").find((button) => button.textContent === "Plain")!);
  assert.deepEqual(parts().map((part) => part.localName), ["h2"]);
});
