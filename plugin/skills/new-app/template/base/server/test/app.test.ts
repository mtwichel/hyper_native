import assert from "node:assert/strict";
import { test } from "node:test";
import { TestClient } from "hyper-native/testing";
import { createApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

// Each `TestClient` is one person with the app open, with no device and no port.
const openApp = async (store = new Store()) => {
  const user = new TestClient(createApp(store));
  await user.open();
  return user;
};

test("every tab opens", async () => {
  const user = await openApp();
  for (const tab of ["Items", "About"]) {
    await user.tap(tab);
    assert.equal(user.screen.get("title"), tab);
  }
});

test("a new item closes the sheet and refreshes the list", async () => {
  const user = await openApp();
  await user.tap("New item");
  assert.deepEqual(user.places, ["/items", "sheet /items/new"]);
  await user.fill("Title", "Tea & <cake>");
  await user.tap("Add");
  assert.deepEqual(user.places, ["/items"]);
  assert.ok(user.has({ tag: "item", title: "Tea & <cake>" }));
});

test("a form with a mistake comes back filled in", async () => {
  const user = await openApp();
  await user.tap("New item");
  await user.fill("Title", " ");
  await user.fill("Notes", "Keep me");
  await user.tap("Add");
  assert.equal(user.status, 422);
  assert.equal(user.find("Title").get("error"), "Give it a title.");
  assert.equal(user.value("Notes"), "Keep me");
});

test("a deleted item leaves the list, after a question", async () => {
  const store = new Store();
  store.add("Milk", "");
  const user = await openApp(store);
  await user.tap("Milk");
  await user.tap("Delete");
  assert.equal(user.question?.title, "Delete this item?");
  await user.confirm();
  assert.deepEqual(user.places, ["/items"]);
  assert.ok(!user.has("Milk"));
});

test("an address that is gone says so, and leads somewhere", async () => {
  const user = await openApp();
  await user.open("/items/99");
  assert.equal(user.status, 404);
  await user.tap("Back to the start");
  assert.deepEqual(user.places, ["/items"]);
});
