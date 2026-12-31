import assert from "node:assert/strict";
import { test } from "node:test";

test("a submit button has only attributes that work", () => {
  // The type checker does the real work here: an error that is missing is an error too.
  const buttons = [
    <button label="Save" submit confirm="Sure?" loading-title="Saving" />,
    <button label="Save" submit="f" post="/drafts" target="#drafts" swap="append" />,
    // @ts-expect-error The form says where the answer goes.
    <button label="Save" submit="f" target="#drafts" />,
    // @ts-expect-error
    <button label="Save" submit="f" open="push" />,
    // @ts-expect-error
    <button label="Save" submit="f" post="/drafts" close="sheet" />,
    // @ts-expect-error
    <button label="Save" submit="f" trigger="appear" />,
    // @ts-expect-error A submit button never asks about unsaved changes.
    <button label="Save" submit="f" guard="sheet" />,
    <button label="Cancel" delete="/drafts/7" guard="sheet" />,
    <button label="Load" get="/more" target="#list" swap="append" trigger="appear" />,
  ];
  assert.equal(String(buttons[0]), '<button label="Save" submit="true" confirm="Sure?" loading-title="Saving"/>');
});

test("a suggestion can have a request", () => {
  const option = <option value="12 Main St" label="12 Main St, Boise" get="/places/7" />;
  assert.equal(String(option), '<option value="12 Main St" label="12 Main St, Boise" get="/places/7"/>');
});
