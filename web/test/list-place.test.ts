import "./setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperElement } from "../src/core/element.ts";
import { hasMisplacedList, isPlain, reachesTop } from "../src/ui/list-place.ts";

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

test("a screen is plain if all its lists are", () => {
  const plain = (xml: string) => isPlain(HyperElement.parse(`<screen>${xml}</screen>`).children);
  assert.ok(plain("<text/><form><slot><list style='plain'/></slot></form><list style='plain'/>"));
  assert.ok(!plain("<list style='plain'/><list/>"));
  assert.ok(!plain("<text/>"));
});

test("a picture reaches the top only if the bar lets it", () => {
  const reaches = (bar: string, xml: string) => reachesTop(HyperElement.parse(`<screen ${bar}>${xml}</screen>`));
  for (const bar of ["bar='hidden'", "bar='overlay'"]) {
    assert.ok(reaches(bar, "<toolbar/><form><slot><image/></slot></form><list/>"));
    assert.ok(!reaches(bar, "<text/><image/>"));
    assert.ok(!reaches(bar, "<list><item/></list><image/>"));
  }
  assert.ok(!reaches("", "<image/>"));
  assert.ok(!reaches("bar='overlay'", "<search/><image/>"));
});
