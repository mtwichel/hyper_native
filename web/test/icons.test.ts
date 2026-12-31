import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { coreIcons } from "../src/ui/icons.ts";

const names = Object.keys(coreIcons).sort();
const inRepository = (path: string, pattern: RegExp) =>
  [...readFileSync(new URL(`../../${path}`, import.meta.url), "utf8").matchAll(pattern)].map((match) => match[1]).sort();

test("every client has the same icons, and the documentation shows them", () => {
  assert.ok(names.length >= 60);
  const android = "android/hyper/src/main/kotlin/dev/hypernative/ui";
  assert.deepEqual([...inRepository(`${android}/Icons.kt`, /^    "([\w-]+)" to /gm), ...inRepository(`${android}/IconPaths.kt`, /^    "([\w-]+)" to /gm)].sort(), names);
  assert.deepEqual(inRepository("swift/Sources/HyperNative/UI/CoreIcons.swift", /"([\w-]+)": "/g), names);
  assert.deepEqual(inRepository("flutter/lib/src/ui/icons.dart", /^  '([\w-]+)': /gm), names);
  assert.deepEqual(inRepository("docs/components/icon.mdx", /<chip icon="([\w-]+)">\1</g), names);
});
