import "./setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperElement } from "../src/core/element.ts";
import { hasMisplacedList } from "../src/ui/list-place.ts";

const isWrong = (xml: string) => hasMisplacedList(HyperElement.parse(`<screen>${xml}</screen>`).children);

test("a list belongs in a screen, or in a form or slot there", () => {
  assert.ok(!isWrong("<column/><list><section><item/></section></list><text/>"));
  assert.ok(!isWrong("<form><slot><list/></slot></form>"));
  assert.ok(isWrong("<column><list/></column>"));
  assert.ok(isWrong("<form><row><slot><list/></slot></row></form>"));
  assert.ok(isWrong("<list><list/></list>"));
  assert.ok(!isWrong("<slot><grid/></slot>"));
  assert.ok(isWrong("<column><grid/></column>"));
});
