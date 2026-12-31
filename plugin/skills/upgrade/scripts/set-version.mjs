#!/usr/bin/env node
// Points an app's server and all its clients at one version of hyper_native, or says which ones they use.
// node set-version.mjs --dir ./trip-notes [--version 0.3.0]
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { parseArgs } from "node:util";

const { values: { dir, version } } = parseArgs({ options: { dir: { type: "string", default: "." }, version: { type: "string" } } });
if (version && !/^\d+\.\d+\.\d+$/.test(version)) {
  console.error("--version: use a number such as 0.3.0.");
  process.exit(1);
}

const project = existsSync(join(dir, "ios")) && readdirSync(join(dir, "ios")).find((file) => file.endsWith(".xcodeproj"));
const number = String.raw`\d+\.\d+\.\d+`;
/** The file of each part, and what is before and after each version in it. An address on GitHub has two. */
const places = [
  ["server", "package.json", String.raw`"hyper-native":\s*"[^"]*?/v`, String.raw`/hyper-native-`],
  ["web", "package.json", String.raw`"hyper-native-web":\s*"[^"]*?/v`, String.raw`/hyper-native-web-`],
  ["ios", project && `ios/${project}/project.pbxproj`, String.raw`hyper_native(?:\.git)?";\s*requirement = \{[^}]*?ersion = "?`],
  ["android", "android/gradle/libs.versions.toml", String.raw`io\.github\.mtwichel:hyper-native",\s*version\s*=\s*"`],
  ["flutter", "flutter/pubspec.yaml", String.raw`\n  hyper_native:\n(?: {4}.*\n)*? +ref: ['"]?v`],
];

let isMissing = false;
for (const [part, file, before, again] of places) {
  const path = file && join(dir, file);
  const text = path && existsSync(path) ? readFileSync(path, "utf8") : "";
  const isUsed = file === "package.json" ? text.includes(`"${part === "web" ? "hyper-native-web" : "hyper-native"}"`) : existsSync(join(dir, part));
  if (!isUsed) continue;
  const pattern = new RegExp(`(${before})(${number})${again ? `(${again})${number}` : "()"}`, "g");
  const old = [...text.matchAll(pattern)].map((match) => match[2]);
  if (!old.length) {
    console.error(`${part}: no version found${file ? ` in ${file}` : ""}. Set it by hand.`);
    isMissing = true;
  } else if (version) {
    writeFileSync(path, text.replace(pattern, (_, start, __, middle) => start + version + (middle && middle + version)));
    console.log(`${part}: ${old.join(", ")} -> ${version} in ${file}`);
  } else console.log(`${part}: ${old.join(", ")} in ${file}`);
}
if (isMissing) process.exitCode = 1;
