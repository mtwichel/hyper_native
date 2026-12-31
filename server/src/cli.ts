#!/usr/bin/env node
/** Commands for the folder of an app: `hyper-native check` and `hyper-native versions`. */
import { checkApp } from "./check.ts";
import { describeMismatch, readVersions } from "./versions.ts";

const [command, folder = "."] = process.argv.slice(2);
if (command === "check") {
  const problems = checkApp(folder);
  for (const each of problems) console.error(each);
  if (problems.length) process.exitCode = 1;
} else if (command === "versions") {
  // Only a hint before `npm run dev`, so it never fails.
  const versions = readVersions(folder);
  console.log(describeMismatch(versions) ?? [...versions].map(([name, version]) => `${name} ${version}`).join(", "));
} else {
  console.error("Usage: hyper-native check|versions [folder]");
  process.exitCode = 1;
}
