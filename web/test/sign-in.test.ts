import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import type { SignInResult } from "../src/core/sign-in.ts";
import { mount, Registry } from "../src/index.ts";
import { SignInRedirect } from "../src/ui/sign-in.ts";
import { FakeServer } from "./fake-server.ts";

const page = "https://id.test/authorize?client_id=1&state=s1&code_challenge=x";
let server: FakeServer;
let opened: (string | undefined)[];
let finish: (result: SignInResult) => void;

beforeEach(() => {
  server = new FakeServer().on("GET /", '<app href="/sign-in"/>', { status: 401 })
    .on("GET /sign-in", `<screen title="Sign in"><button id="go" post="/start"/>
      <button id="direct" get="${page.replaceAll("&", "&amp;")}" open="auth" callback="/callback"/></screen>`)
    .on("POST /start", "", { status: 204, "nav-open": `auth /callback ${page}` })
    .on("GET /callback?code=c&state=s1", '<app href="/home"/>', { "nav-message": "success Welcome" })
    .on("GET /callback?cancelled=true", "", { status: 204, "nav-message": "Cancelled" })
    .on("GET /home", '<screen title="Home"/>');
  opened = [];
});

function make() {
  return new HyperApp({
    home: new URL("http://shop.test/"), transport: server.send, inputs: new Map(), catalogs: [],
    signIn: (url) => {
      opened.push(url?.href);
      return new Promise((resolve) => (finish = resolve));
    },
  });
}
async function start(restoring?: string) {
  const app = make();
  await app.start({ restoring });
  const tap = (id: string) => app.tap(app.visibleScreen!.content!.first((each) => each.id === id)!, app.visibleScreen!);
  const end = async (result: SignInResult) => {
    finish(result);
    await wait(5);
  };
  return { app, tap, end };
}

test("the way back asks for the callback, and its answer counts like any other", async () => {
  for (const id of ["go", "direct"]) {
    const { app, tap, end } = await start();
    await tap(id);
    assert.equal(opened.at(-1), page);
    await end({ returned: "com.example.app:/sign-in?code=c&state=s1#_" });
    assert.equal(server.requests.at(-2), "GET /callback?code=c&state=s1");
    assert.equal(app.visibleScreen?.title, "Home");
    assert.equal(app.message?.text, "Welcome");
  }
});

test("someone else's callback is refused without a request", async () => {
  for (const address of ["x:/?code=evil&state=s2", "x:/?code=evil", "x:/", "x:/?code=evil&state=s2&state=s1", "x:/?code=evil#state=s1"]) {
    const { app, tap, end } = await start();
    await tap("go");
    const before = server.requests.length;
    await end({ returned: address });
    assert.equal(server.requests.length, before, address);
    assert.equal(app.message?.text, "Signing in didn't work. Please try again.");
    assert.equal(app.visibleScreen?.title, "Sign in");
  }
});

test("only the latest sign-in counts", async () => {
  const { tap, end } = await start();
  await tap("go");
  const first = finish;
  await tap("go");
  first({ returned: "x:/?code=c&state=s1" });
  await wait(5);
  assert.equal(server.requests.at(-1), "POST /start");
  await end({ returned: "x:/?code=c&state=s1" });
  assert.equal(server.requests.at(-1), "GET /home");
});

test("the server hears of a cancelled one, and the user stays where they were", async () => {
  const { app, tap, end } = await start();
  await tap("go");
  await end("cancelled");
  assert.equal(server.requests.at(-1), "GET /callback?cancelled=true");
  assert.equal(app.visibleScreen?.title, "Sign in");
  assert.equal(app.message?.text, "Cancelled");
  // A server that has nothing to say to it is no error.
  server.on("GET /callback?cancelled=true", "", { status: 404 });
  await tap("go");
  await end("cancelled");
  assert.equal(app.visibleScreen?.errorMessage, undefined);
});

test("a page that can't be opened says so", async () => {
  const { app, tap, end } = await start();
  await tap("go");
  await end("failed");
  assert.equal(server.requests.at(-1), "POST /start");
  assert.equal(app.message?.text, "Couldn't open the page to sign in.");
});

test("an address without a state, or that is not on the web, does not open", async () => {
  for (const open of [
    "auth /callback https://id.test/authorize", "auth https://evil.test/callback https://id.test/?state=1",
    "auth /callback javascript:alert(1)//?state=1", "auth /callback mailto:a@b.test?state=1", "auth /callback",
  ]) {
    server.on("POST /start", "", { status: 204, "nav-open": open });
    const { tap } = await start();
    await tap("go");
    assert.deepEqual(opened, [], open);
  }
});

test("a sign-in goes on after the page was away", async () => {
  const { app, tap } = await start();
  await tap("go");
  const saved = app.save()!;
  const next = await start(saved);
  assert.deepEqual(opened, [page, undefined]);
  await next.end({ returned: "http://shop.test/callback?code=c&state=s1" });
  assert.equal(next.app.visibleScreen?.title, "Home");
  assert.equal(JSON.parse(next.app.save()!).signIn, undefined);
});

// In the browser

const host = document.getElementById("app")!;
let stop = () => {};
afterEach(() => {
  stop();
  stop = () => {};
  sessionStorage.clear();
  history.replaceState(null, "", "/");
});

/** Leaves for the page, and opens the app again at an address. */
async function comeBack(address: string, state: unknown = null) {
  const { app, tap } = await start();
  await tap("go");
  sessionStorage.setItem("hyper http://shop.test/", app.save()!);
  server.requests.length = 0;
  history.replaceState(state, "", address);
  stop = mount(host, { registry: new Registry(), transport: server.send });
  await wait(30);
}

test("the browser comes back to the callback's address, which does not stay", async () => {
  await comeBack("/callback?code=c&state=s1");
  assert.equal(server.requests.filter((each) => each.startsWith("GET /callback")).join(), "GET /callback?code=c&state=s1");
  assert.equal(location.href, "http://shop.test/home");
  assert.match(document.title, /^Home/);
});

test("the browser refuses someone else's callback", async () => {
  await comeBack("/callback?code=evil&state=s2");
  assert.deepEqual(server.requests, ["GET /", "GET /sign-in"]);
  assert.match(host.querySelector(".h-toast")!.textContent!, /didn't work/);
  assert.equal(location.search, "");
});

test("going back from the page cancels", async () => {
  const place = { tab: "", layers: [{ cover: false, screens: [{ key: "k", url: "http://shop.test/sign-in", title: "" }] }] };
  await comeBack("/sign-in", { hyper: { place, trail: [] } });
  assert.ok(server.requests.includes("GET /callback?cancelled=true"));
});

test("the app is saved before the browser leaves", () => {
  const redirect = new SignInRedirect(null, false);
  let isSaved = false;
  // jsdom goes nowhere.
  void redirect.run(new URL("http://shop.test/#away"), () => (isSaved = true));
  assert.ok(isSaved);
  assert.equal(redirect.hasReturned, false);
});
