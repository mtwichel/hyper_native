import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import type { Request } from "../src/core/transport.ts";
import { FakeServer } from "./fake-server.ts";

// "Notifications" in docs/protocol.md. PushTests.swift, PushTest.kt and push_test.dart have the same tests.

let server: FakeServer;
let app: HyperApp;
/** What the push service has given, and what the user would answer. */
let token: string | undefined;
let answer: string | undefined;
let asked: number;
let headers: Request["headers"][];

const newApp = (canPush = true) =>
  new HyperApp({
    home: new URL("http://shop.test/"), inputs: new Map(), catalogs: ["core/1"],
    transport: (request) => (headers.push(request.headers), server.send(request)),
    push: !canPush ? undefined : (mayAsk) => {
      if (mayAsk) {
        asked++;
        token = answer;
      }
      return token;
    },
  });
const perform = (xml: string) => app.perform(HyperElement.parse(xml), app.visibleScreen!);
const settled = () => wait(5);
const posts = () => server.requests.filter((request) => request.startsWith("POST"));

beforeEach(() => {
  server = new FakeServer()
    .on("GET /", '<app href="/home" push="/devices"/>')
    .on("GET /home", '<screen title="Home"><text id="state" tone="secondary"/></screen>')
    .on("POST /devices", '<update target="#state" tone="success"/>');
  token = undefined;
  answer = "abc";
  asked = 0;
  headers = [];
  app = newApp();
});

test("a control asks, and the server gets the token", async () => {
  await app.start();
  await settled();
  assert.deepEqual([asked, posts()], [0, []]);
  await perform('<button ask="push"/>');
  assert.equal(asked, 1);
  assert.deepEqual(posts(), ["POST /devices token=abc&permission=granted"]);
  assert.equal(app.visibleScreen!.content!.first(({ id }) => id === "state")!.get("tone"), "success");
  assert.equal(app.visibleScreen!.busy.size, 0);
  assert.ok(HyperElement.parse('<button ask="push"/>').isTappable);
});

test("the server hears that the user refused", async () => {
  answer = undefined;
  await app.start();
  await perform('<button ask="push"/>');
  assert.deepEqual(posts(), ["POST /devices permission=denied"]);
});

test("a response can ask", async () => {
  server.on("POST /orders", "", { "hyper-ask": "push", "nav-open": "push /home" });
  await app.start();
  await perform('<button post="/orders"/>');
  assert.equal(asked, 1);
  assert.deepEqual(server.requests.slice(2), ["POST /orders", "GET /home", "POST /devices token=abc&permission=granted"]);
});

test("a token is sent at the start, and again when it changes", async () => {
  token = "abc";
  await app.start();
  await settled();
  app.refreshPush();
  await settled();
  assert.deepEqual(posts(), ["POST /devices token=abc&permission=granted"]);
  token = "def";
  app.refreshPush();
  await settled();
  assert.equal(posts()[1], "POST /devices token=def&permission=granted");
  // The user has turned them off in the settings.
  token = undefined;
  await app.comeBack(1000);
  await settled();
  assert.equal(posts()[2], "POST /devices token=def&permission=denied");
  assert.deepEqual([asked, posts().length], [0, 3]);
});

test("what did not arrive is sent again", async () => {
  token = "abc";
  server.on("POST /devices", "", { status: 503 });
  await app.start();
  await settled();
  assert.equal(app.visibleScreen!.errorMessage, undefined);
  await app.comeBack(1000);
  await settled();
  assert.equal(posts().length, 2);
  // Whoever asked has to know.
  await perform('<button ask="push"/>');
  assert.ok(app.visibleScreen!.errorMessage);
});

test("signing out tells the server which device to forget", async () => {
  token = "abc";
  await app.start();
  await settled();
  server.on("POST /sign-out", '<app href="/home"/>');
  await perform('<button post="/sign-out"/>');
  assert.equal(headers.at(-2)!["Hyper-Push-Token"], "abc");
  await perform('<button post="/other"/>');
  assert.equal(headers.at(-1)!["Hyper-Push-Token"], undefined);
  await settled();
  assert.equal(posts().filter((post) => post.includes("devices")).length, 1);
  // Someone else signs in.
  server.on("POST /sign-in", '<app href="/home" push="/devices"/>');
  await perform('<button post="/sign-in"/>');
  await settled();
  assert.equal(posts().filter((post) => post.includes("devices")).length, 2);
});

test("only an app with a push function says that it can", async () => {
  await app.start();
  assert.equal(headers[0]["Hyper-Client"], "web; push");
  app = newApp(false);
  await app.start();
  await perform('<button ask="push"/>');
  assert.equal(headers.at(-1)!["Hyper-Client"], "web");
  assert.deepEqual(posts(), []);
});
