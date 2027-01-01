import "./setup.ts";
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import { locationHeader, type Location } from "../src/core/location.ts";
import type { Request } from "../src/core/transport.ts";
import { locate } from "../src/ui/locate.ts";
import { FakeServer } from "./fake-server.ts";

// "Where the user is" in docs/protocol.md. LocationTests.swift, LocationTest.kt and location_test.dart have the same tests.

const place = { latitude: 52.3702157, longitude: 4.8951679, accuracy: 12.4 };
let server: FakeServer;
let app: HyperApp;
let answer: Location;
/** Whether each question was for the exact place. */
let asked: boolean[];
let during: () => Promise<unknown>;
let headers: Request["headers"][];
const perform = (xml: string) => app.perform(HyperElement.parse(xml), app.visibleScreen!);
const sent = () => headers.at(-1)!["Hyper-Location"];

beforeEach(async () => {
  server = new FakeServer()
    .on("GET /", '<app href="/home"/>')
    .on("GET /home", '<screen title="Home"><form id="f"><text-field name="q" value="tea"/></form><text id="shops" get="/shops" ask="location" trigger="appear" target="this"/></screen>')
    .on("GET /other", '<screen title="Other"/>')
    .on("POST /near", "")
    .on("GET /shops", "<text>Here</text>");
  answer = place;
  asked = [];
  headers = [];
  during = async () => {};
  app = new HyperApp({
    home: new URL("http://shop.test/"), inputs: new Map([["text-field", () => ""]]), catalogs: ["core/1"],
    transport: (request) => (headers.push(request.headers), server.send(request)),
    locate: async (isPrecise) => {
      asked.push(isPrecise);
      await during();
      return answer;
    },
  });
  await app.start();
});

test("the place goes along in a header, to about a kilometer", async () => {
  during = async () => assert.equal(app.visibleScreen!.busy.size, 1);
  await perform('<button post="/near" ask="location" submit="f"/>');
  assert.deepEqual(asked, [false]);
  assert.equal(sent(), "granted; latitude=52.37; longitude=4.90; accuracy=812");
  // Not in the address or the form.
  assert.equal(server.requests.at(-1), "POST /near q=tea");
  assert.equal(app.visibleScreen!.busy.size, 0);
  // Only that request has it.
  await perform('<button post="/near"/>');
  assert.equal(sent(), undefined);
});

test("an app can ask for the exact place", async () => {
  await perform('<button get="/shops" target="#shops" ask="precise-location"/>');
  assert.deepEqual(asked, [true]);
  assert.equal(sent(), "granted; latitude=52.370216; longitude=4.895168; accuracy=12");
  assert.equal(server.requests.at(-1), "GET /shops");
});

test("the server hears that the user refused, or that the device can't tell", async () => {
  for (const why of ["denied", "unavailable"] as const) {
    answer = why;
    await perform('<button post="/near" ask="location"/>');
    assert.equal(sent(), why);
  }
});

test("nothing asks but what the user does", async () => {
  const count = server.requests.length;
  const element = app.visibleScreen!.content!.first(({ id }) => id === "shops")!;
  await app.perform(element, app.visibleScreen!);
  for (const trigger of ["appear", "every 5s", "after 5s"]) await perform(`<text post="/near" ask="location" trigger="${trigger}"/>`);
  // The position would have to be in the address of the screen.
  await perform('<button get="/other" ask="location"/>');
  assert.deepEqual(asked, []);
  assert.equal(server.requests.length, count);
});

test("nothing is sent once the screen has closed", async () => {
  await perform('<button get="/other"/>');
  during = () => app.setPath([], app.single!);
  await perform('<button post="/near" ask="location"/>');
  assert.deepEqual(asked, [false]);
  assert.ok(!server.requests.includes("POST /near"));
});

test("places near zero, and odd ones", () => {
  assert.equal(locationHeader({ latitude: -0.0000001, longitude: -179.999999, accuracy: -1 }, true), "granted; latitude=-0.000000; longitude=-179.999999; accuracy=0");
});

test("what the browser says", async () => {
  const set = (geolocation: unknown) => Object.defineProperty(navigator, "geolocation", { value: geolocation, configurable: true });
  set(undefined);
  assert.equal(await locate(false), "unavailable");
  let options: PositionOptions | undefined;
  set({ getCurrentPosition: (found: any, _: any, given: any) => ((options = given), found({ coords: place })) });
  assert.deepEqual(await locate(true), place);
  assert.equal(options!.enableHighAccuracy, true);
  for (const [code, why] of [[1, "denied"], [2, "unavailable"], [3, "unavailable"]] as const) {
    set({ getCurrentPosition: (_: any, failed: any) => failed({ code }) });
    assert.equal(await locate(false), why);
  }
  set(undefined);
});
