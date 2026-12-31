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
  "map/web/package.json": /("version": ")[^"]+/,
  "map/flutter/pubspec.yaml": /(^version: ).+/m,
  ".claude-plugin/marketplace.json": /("ref": "v)[^"]+/,
};
for (const [file, pattern] of Object.entries(places)) {
  const text = readFileSync(file, "utf8");
  if (!pattern.test(text)) throw new Error(`No version in ${file}`);
  writeFileSync(file, text.replace(pattern, (_, before) => before + version));
}
// The map names the client that it is for.
for (const [file, pattern] of [["map/web/package.json", /("hyper-native-web": ")[^"]+/], ["map/flutter/pubspec.yaml", /(ref: v)[\d.]+/]]) {
  writeFileSync(file, readFileSync(file, "utf8").replace(pattern, (_, before) => before + version));
}
const lock = JSON.parse(readFileSync("package-lock.json", "utf8"));
for (const folder of ["server", "web", "map/web"]) lock.packages[folder].version = version;
lock.packages["map/web"].peerDependencies["hyper-native-web"] = version;
writeFileSync("package-lock.json", JSON.stringify(lock, null, 2) + "\n");
// The install instructions name it in several places.
for (const file of ["README.md", "docs/start.md", "docs/map.md"]) {
  const text = readFileSync(file, "utf8");
  writeFileSync(file, text.replace(/(\/v|hyper-native(?:-web)?(?:-map)?[-:]|ref: v|--branch v)\d+\.\d+\.\d+/g, (_, before) => before + version));
}
copyFileSync("docs/protocol.md", "plugin/skills/build-feature/references/protocol.md");
