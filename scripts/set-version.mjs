// Writes one version into every package, and gives the plugin the current protocol. The marketplace
// installs the plugin from the release's tag, so that its skills describe that release and not `main`.
import { copyFileSync, readFileSync, writeFileSync } from "node:fs";

const version = process.argv[2];
const places = {
  "server/package.json": /("version": ")[^"]+/,
  "plugin/.claude-plugin/plugin.json": /("version": ")[^"]+/,
  "flutter/pubspec.yaml": /(^version: ).+/m,
  "android/gradle.properties": /(^hyper\.version=).+/m,
  "web/package.json": /("version": ")[^"]+/,
  ".claude-plugin/marketplace.json": /("ref": "v)[^"]+/,
};
for (const [file, pattern] of Object.entries(places)) {
  const text = readFileSync(file, "utf8");
  if (!pattern.test(text)) throw new Error(`No version in ${file}`);
  writeFileSync(file, text.replace(pattern, (_, before) => before + version));
}
const lock = JSON.parse(readFileSync("package-lock.json", "utf8"));
for (const folder of ["server", "web"]) lock.packages[folder].version = version;
writeFileSync("package-lock.json", JSON.stringify(lock, null, 2) + "\n");
// The install instructions name it in several places.
for (const file of ["README.md", "docs/start.md"]) {
  const text = readFileSync(file, "utf8");
  writeFileSync(file, text.replace(/(\/v|hyper-native(?:-web)?[-:]|ref: v|--branch v)\d+\.\d+\.\d+/g, (_, before) => before + version));
}
copyFileSync("docs/protocol.md", "plugin/skills/build-feature/references/protocol.md");
