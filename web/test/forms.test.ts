import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { HyperApp } from "../src/core/app.ts";
import { HyperElement } from "../src/core/element.ts";
import { Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// The same rules as FormTests.swift, FormTest.kt and forms_test.dart.

let server: FakeServer;
let app: HyperApp;

beforeEach(() => void (server = new FakeServer()));
afterEach(() => app.stop());

/** An app with one screen. */
async function start(screen: string, restoring?: string) {
  server.on("GET /", '<app href="/form"/>').on("GET /form", screen);
  app = new HyperApp({
    home: new URL("http://shop.test/"), transport: (request) => server.send(request),
    inputs: new Registry().inputs, catalogs: ["core/1"], isDebug: true,
  });
  await app.start({ restoring });
}

const visible = () => app.visibleScreen!;
const find = (id: string) => visible().content!.first((each) => each.id === id) ?? assert.fail(`No ${id}`);
const named = (name: string) => visible().content!.first((each) => each.get("name") === name) ?? assert.fail(`No ${name}`);
const tap = (id: string) => app.tap(find(id), visible());

test("a hidden value is sent, and an update can change it", async () => {
  await start('<screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list><button id="save" submit=""/></form></screen>');
  server.on("POST /save", '<update target="#version" value="8"/>');
  await tap("save");
  await tap("save");
  assert.deepEqual(server.requests.slice(2), ["POST /save version=7&name=", "POST /save version=8&name="]);
  assert.doesNotMatch(app.save()!, /version/);
});

test("an input can send its whole form", async () => {
  await start(`<screen><form post="/save"><hidden name="id" value="7"/><text-field name="start" get="/times" include="form" target="#end"/>
    <text-field name="title"/></form><text id="end"/></screen>`);
  server.on("GET /times?id=7&start=9&title=Tea", '<text id="end">10</text>');
  app.enter("Tea", named("title"), visible());
  app.enter("9", named("start"), visible());
  await wait(10);
  assert.equal(server.requests.at(-1), "GET /times?id=7&start=9&title=Tea");
  assert.equal(find("end").text, "10");
});

test("a form asks when an input changes, once the typing pauses", async () => {
  await start('<screen><form post="/price" trigger="change" target="#price"><text-field name="a"/><text-field name="b"/></form><text id="price"/></screen>');
  server.on("POST /price", '<text id="price">3</text>');
  app.enter("1", named("a"), visible(), 20);
  app.enter("2", named("b"), visible(), 20);
  await wait(50);
  assert.deepEqual(server.requests.slice(2), ["POST /price a=1&b=2"]);
  assert.equal(find("price").text, "3");
});

test("an answer keeps what was typed while it was on its way", async () => {
  await start(`<screen><form id="f"><text-field name="a" post="/calc" include="form" target="#f"/><text-field name="b"/>
    <text-field name="p" kind="password"/></form></screen>`);
  server.on("POST /calc", '<form id="f"><text-field name="a" value="10"/><text-field name="b" value="old"/><text-field name="p" kind="password"/></form>');
  server.during.set("POST /calc", async () => app.enter("new", named("b"), visible()));
  app.enter("secret", named("p"), visible());
  app.enter("1", named("a"), visible());
  await wait(10);
  assert.deepEqual(["a", "b", "p"].map((name) => app.value(named(name), visible())), ["10", "new", "secret"]);
});

test("a change is sent even if an answer replaced its form meanwhile", async () => {
  await start('<screen><form post="/price" trigger="change" target="this"><text-field name="a"/><text-field name="b"/></form></screen>');
  server.on("POST /price", '<form post="/price" trigger="change" target="this"><text-field name="a" value="1"/><text-field name="b"/></form>');
  server.during.set("POST /price", async () => app.enter("2", named("b"), visible(), 20));
  app.enter("1", named("a"), visible());
  await wait(60);
  assert.equal(server.requests.at(-1), "POST /price a=1&b=2");
  assert.equal(server.requests.length, 4);
});

test("a submit button can have its own address", async () => {
  await start(`<screen><form id="order" post="/price" trigger="change" target="#price"><text-field name="a"/></form>
    <text id="price"/><button id="buy" submit="order" post="/orders" target="this"/></screen>`);
  server.on("POST /orders", '<text id="buy">Thanks</text>');
  app.enter("1", named("a"), visible(), 20);
  await tap("buy");
  await wait(40);
  assert.deepEqual(server.requests.slice(2), ["POST /orders a=1"]);
  assert.equal(find("buy").text, "Thanks");
});

/** A sheet with a guarded form, over the first screen. */
async function openGuarded() {
  await start('<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>');
  server.on("GET /edit", `<screen title="Edit"><button id="cancel" close="sheet"/><button id="more" get="/more"/>
    <form id="f" post="/save" guard="Discard changes?"><hidden name="v" value="1"/><text-field name="a" value="x"/></form>
    <button id="save" submit="f"/></screen>`).on("GET /more", '<screen title="More"/>');
  await tap("edit");
}
const question = () => visible().confirming?.get("confirm");
const closeSheet = () => app.dismiss(app.baseLayer!);

test("a form with changes asks before it is closed", async () => {
  await openGuarded();
  app.enter("y", named("a"), visible());
  await tap("cancel");
  assert.equal(question(), "Discard changes?");
  assert.equal(visible().title, "Edit");
  visible().confirming = undefined;
  // Also from a screen on top of it.
  await tap("more");
  await closeSheet();
  assert.equal(question(), "Discard changes?");
  await app.perform(visible().confirming!, visible());
  assert.equal(visible().title, "Home");
});

test("going back in a stack asks too", async () => {
  await openGuarded();
  server.on("GET /more", '<screen title="More"><form guard="Sure?"><text-field name="b"/></form></screen>');
  await tap("more");
  app.enter("y", named("b"), visible());
  await app.setPath([], app.baseLayer!.presented!);
  assert.equal(question(), "Sure?");
  await app.perform(visible().confirming!, visible());
  assert.equal(visible().title, "Edit");
});

test("nothing is asked if nothing was changed, or without a guard", async () => {
  await openGuarded();
  app.enter("y", named("a"), visible());
  app.enter("x", named("a"), visible());
  await closeSheet();
  assert.equal(visible().title, "Home");
  server.on("GET /edit", '<screen title="Edit"><form><text-field name="a"/></form></screen>');
  await tap("edit");
  app.enter("y", named("a"), visible());
  await closeSheet();
  assert.equal(visible().title, "Home");
});

test("a link asks if it closes a form, and not if it opens on top", async () => {
  await openGuarded();
  app.enter("y", named("a"), visible());
  await app.openLink("/more");
  assert.deepEqual([visible().title, question()], ["More", undefined]);
  const before = server.requests.length;
  await app.openLink("/form");
  assert.deepEqual([visible().title, question(), server.requests.length], ["More", "Discard changes?", before]);
  await app.perform(visible().confirming!, visible());
  assert.equal(visible().title, "Home");
  assert.deepEqual(server.requests.slice(before), ["GET /form"]);
});

test("another tab, and what the server opens, lose nothing and ask nothing", async () => {
  await start('<screen title="Form"><form guard="Sure?"><text-field name="a"/></form></screen>');
  server.on("GET /", '<app><tab id="form" href="/form"/><tab id="more" href="/more"/></app>').on("GET /more", '<screen title="More"/>');
  await app.start();
  app.enter("y", named("a"), visible());
  await app.select("more");
  assert.deepEqual([visible().title, question()], ["More", undefined]);
  await app.select("form");
  assert.equal(app.value(named("a"), visible()), "y");
  server.on("POST /go", "", { status: 204, "nav-open": "sheet /more" });
  await app.perform(HyperElement.parse('<button post="/go"/>'), visible());
  assert.deepEqual([visible().title, question()], ["More", undefined]);
});

test("the server closes a guarded form without a question", async () => {
  await openGuarded();
  server.on("POST /save", "", { status: 204, "nav-close": "sheet" });
  app.enter("y", named("a"), visible());
  await tap("save");
  assert.equal(visible().title, "Home");
  assert.equal(question(), undefined);
});

test("changes stay unsaved after an error, and not after a success", async () => {
  await openGuarded();
  server.on("POST /save", '<screen title="Edit"><form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="y" error="No"/></form><button id="save" submit="f"/></screen>', { status: 422 });
  app.enter("y", named("a"), visible());
  await tap("save");
  assert.equal(named("a").get("error"), "No");
  await closeSheet();
  assert.equal(question(), "Discard changes?");
  visible().confirming = undefined;
  server.on("POST /save", "", { status: 204 });
  await tap("save");
  await closeSheet();
  assert.equal(visible().title, "Home");
});

/** A sheet with a guarded form, and controls that have the server close it. */
async function openDraft() {
  await start('<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>');
  server.on("GET /edit", `<screen title="Edit"><button id="drop" delete="/draft" guard="sheet"/><button id="plain" delete="/draft"/>
      <button id="sure" delete="/draft" guard="sheet" confirm="Really?"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="x"/><button id="save" submit="" delete="/draft" guard="sheet"/></form></screen>`)
    .on("GET /more", '<screen title="More"><button id="here" delete="/draft" guard="screen"/><button id="all" delete="/draft" guard="sheet"/></screen>')
    .on("DELETE /draft", "", { status: 204, "nav-close": "sheet" });
  await tap("edit");
}

test("a control with a guard asks before its request, and only once", async () => {
  await openDraft();
  app.enter("y", named("a"), visible());
  const before = server.requests.length;
  await tap("drop");
  assert.deepEqual([question(), server.requests.length], ["Discard changes?", before]);
  // The user stays, and then does not.
  visible().confirming = undefined;
  assert.equal(app.value(named("a"), visible()), "y");
  await tap("drop");
  await app.perform(visible().confirming!, visible());
  assert.deepEqual([visible().title, question()], ["Home", undefined]);
  assert.deepEqual(server.requests.slice(before), ["DELETE /draft"]);
});

test("a control with a guard asks nothing if nothing was changed, or if it submits the form", async () => {
  await openDraft();
  await tap("drop");
  assert.deepEqual([visible().title, question()], ["Home", undefined]);
  for (const id of ["save", "plain"]) {
    await tap("edit");
    app.enter("y", named("a"), visible());
    await tap(id);
    assert.deepEqual([visible().title, question()], ["Home", undefined], id);
  }
});

test("a control with a guard counts what it may close, and asks its own question instead", async () => {
  await openDraft();
  app.enter("y", named("a"), visible());
  await tap("sure");
  assert.equal(question(), "Really?");
  visible().confirming = undefined;
  await tap("more");
  await tap("all");
  assert.equal(question(), "Discard changes?");
  visible().confirming = undefined;
  await tap("here");
  assert.deepEqual([visible().title, question()], ["Home", undefined]);
});

test("changes stay guarded if the request after the question fails", async () => {
  await openDraft();
  server.on("DELETE /draft", "", { status: 500 });
  app.enter("y", named("a"), visible());
  await tap("drop");
  await app.perform(visible().confirming!, visible());
  assert.deepEqual([visible().title, app.value(named("a"), visible())], ["Edit", "y"]);
  visible().confirming = undefined;
  await closeSheet();
  assert.equal(question(), "Discard changes?");
});

const address = `<screen><form><text-field name="street" get="/find" target="this" swap="inner"/>
    <text-field id="city" name="city"/><text-field id="state" name="state"/><text-field name="note"/></form></screen>`;
/** Types into the street, and then chooses the second suggestion. */
async function chooseStreet() {
  server.on("GET /find?street=ma", '<response><option value="Main St" label="Main St, Ames" get="/places/1"/><option value="Main St" label="Main St, Boise" get="/places/2"/></response>')
    .on("GET /places/2", '<response><update target="#city" value="Boise"/><update target="#state" value="ID"/></response>');
  app.enter("ma", named("street"), visible());
  await wait(10);
  app.choose({ value: "Main St", label: "Main St, Boise" }, named("street"), visible());
}
const values = (...names: string[]) => names.map((name) => app.value(named(name), visible()));

test("a suggestion with a request shows its value at once, and its answer fills in other inputs", async () => {
  await start(address);
  app.enter("Old", named("city"), visible());
  app.enter("Ring twice", named("note"), visible());
  await chooseStreet();
  assert.deepEqual(values("street", "city"), ["Main St", "Old"]);
  await wait(10);
  assert.deepEqual(server.requests.slice(3), ["GET /places/2"]);
  assert.deepEqual(values("street", "city", "state", "note"), ["Main St", "Boise", "ID", "Ring twice"]);
});

test("the answer to a suggestion keeps what was typed while it was on its way", async () => {
  await start(address);
  server.during.set("GET /places/2", async () => app.enter("New", named("city"), visible()));
  await chooseStreet();
  await wait(10);
  assert.deepEqual(values("street", "city", "state"), ["Main St", "New", "ID"]);
});

test("another suggestion takes the place of the last one, and sends nothing without a request", async () => {
  await start(`<screen><form><text-field name="street"><option value="A" label="A" post="/a" include="form"/><option value="B" label="B"/></text-field>
    <text-field id="city" name="city"/></form></screen>`);
  server.on("POST /a", '<update target="#city" value="Ames"/>');
  server.during.set("POST /a", async () => app.choose({ value: "B", label: "B" }, named("street"), visible()));
  app.choose({ value: "A", label: "A" }, named("street"), visible());
  await wait(20);
  assert.deepEqual(server.requests.slice(2), ["POST /a street=A&city="]);
  assert.deepEqual(values("street", "city"), ["B", ""]);
});

test("an update with a value replaces what was typed, and any other keeps it", async () => {
  await start('<screen><button id="go" post="/go"/><text-field id="a" name="a"/><text-field id="b" name="b"/><text-field id="c" name="c"/></screen>');
  server.on("POST /go", '<response><update target="#a" value="10"/><update target="#b" error="No"/><update target="#c" value=""/></response>');
  for (const name of ["a", "b", "c"]) app.enter("1", named(name), visible());
  await tap("go");
  assert.deepEqual(values("a", "b", "c"), ["10", "1", ""]);
});

test("a multi-picker with a marker says that it was sent, also when nothing is chosen", async () => {
  await start(`<screen><form id="f" post="/send"><multi-picker name="x" value="oat" marker="x-sent"/></form><button id="send" submit="f"/>
    <multi-picker name="y" value="a" marker="y-sent" post="/save"/></screen>`);
  await tap("send");
  app.enter("", named("x"), visible());
  app.enter("", named("y"), visible());
  await wait(10);
  await tap("send");
  assert.deepEqual(server.requests.slice(2), ["POST /send x-sent=true&x=oat", "POST /save y-sent=true", "POST /send x-sent=true"]);
});

test("every kind of input counts as a change, and a multi-picker sends each of its values", async () => {
  const inputs = `<text-area id="text" name="text"/><date-field id="date" name="date"/>
    <multi-picker id="many" name="many" value="a" post="/ask" include="form"><option value="a" label="A"/><option value="b" label="B"/></multi-picker>`;
  server.on("POST /ask", "", { status: 204 });
  await start(`<screen title="Home"><form id="f" post="/save" guard="Sure?">${inputs}</form></screen>`);
  for (const [id, value] of [["text", "x"], ["date", "2027-01-10"], ["many", "a\nb"]]) {
    const before = app.value(find(id), visible());
    assert.equal(app.isGuarded, false);
    app.enter(value, find(id), visible());
    assert.equal(app.isGuarded, true, id);
    app.enter(before, find(id), visible());
  }
  app.enter("a\nb", find("many"), visible());
  await wait(10);
  assert.equal(server.requests.at(-1), "POST /ask text=&date=&many=a&many=b");
});
