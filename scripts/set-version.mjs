// Writes one version into every package, and gives the plugin the current protocol.
import { copyFileSync, readFileSync, writeFileSync } from "node:fs";

const version = process.argv[2];
const places = {
  "server/package.json": /("version": ")[^"]+/,
  "plugin/.claude-plugin/plugin.json": /("version": ")[^"]+/,
  "flutter/pubspec.yaml": /(^version: ).+/m,
  "android/gradle.properties": /(^hyper\.version=).+/m,
  "package-lock.json": /("server": \{\s*"name": "hyper-native",\s*"version": ")[^"]+/,
};
for (const [file, pattern] of Object.entries(places)) {
  const text = readFileSync(file, "utf8");
  if (!pattern.test(text)) throw new Error(`No version in ${file}`);
  writeFileSync(file, text.replace(pattern, (_, before) => before + version));
}
// The install instructions name it in several places.
const readme = readFileSync("README.md", "utf8");
writeFileSync("README.md", readme.replace(/(\/v|hyper-native[-:]|ref: v)\d+\.\d+\.\d+/g, (_, before) => before + version));
copyFileSync("docs/protocol.md", "plugin/skills/build-feature/references/protocol.md");
