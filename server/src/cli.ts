#!/usr/bin/env node
/** `hyper-native check` in the folder of an app: see check.ts. */
import { checkApp } from "./check.ts";

const [command, folder = "."] = process.argv.slice(2);
if (command === "check") {
  const problems = checkApp(folder);
  for (const each of problems) console.error(each);
  if (problems.length) process.exitCode = 1;
} else {
  console.error("Usage: hyper-native check [folder]");
  process.exitCode = 1;
}
