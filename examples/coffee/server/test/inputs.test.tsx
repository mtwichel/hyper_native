import assert from "node:assert/strict";
import { test } from "node:test";

test("line breaks and tabs in a value survive XML", () => {
  assert.equal(String(<text-area name="notes" value={"a\r\nb\n\tc"} />), '<text-area name="notes" value="a&#10;b&#10;&#9;c"/>');
});

test("a list of values has one on each line", () => {
  assert.equal(String(<multi-picker name="extra" value={["oat", "a, b"]} />), '<multi-picker name="extra" value="oat&#10;a, b"/>');
});
