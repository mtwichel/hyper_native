// Creates apps with the plugin, for each client and for all of them, installs them and runs their tests.
//   node scripts/check-new-app.mjs              with the packages in dist/, from scripts/pack-npm.mjs
//   node scripts/check-new-app.mjs --published  with the release that the plugin names
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { appendFileSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const isPublished = process.argv.includes("--published");
const read = (file) => readFileSync(join(root, file), "utf8");
const run = (command, args, cwd) => execFileSync(command, args, { cwd, env, stdio: "inherit" });

// Only what a user would get: these would send the app elsewhere.
const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !name.startsWith("HYPER_NATIVE_")));

// The skills describe the release that they install only if all of these are one version.
const { version } = JSON.parse(read("plugin/.claude-plugin/plugin.json"));
const versions = {
  server: JSON.parse(read("server/package.json")).version,
  web: JSON.parse(read("web/package.json")).version,
  flutter: /^version: (.+)$/m.exec(read("flutter/pubspec.yaml"))[1],
  android: /^hyper\.version=(.+)$/m.exec(read("android/gradle.properties"))[1],
  "map for the web": JSON.parse(read("map/web/package.json")).version,
  "map for Flutter": /^version: (.+)$/m.exec(read("map/flutter/pubspec.yaml"))[1],
  marketplace: JSON.parse(read(".claude-plugin/marketplace.json")).plugins[0].source.ref.slice(1),
};
for (const [name, other] of Object.entries(versions)) assert.equal(other, version, `${name} is not at the plugin's version`);

/** Points the app at the packed files, if they have the names that it asks for. */
function usePacked(app) {
  const file = join(app, "package.json");
  const manifest = JSON.parse(readFileSync(file, "utf8"));
  for (const [name, address] of Object.entries(manifest.dependencies)) {
    const packed = /\/releases\/download\/v([^/]+)\/([^/]+)$/.exec(address);
    if (!packed) continue;
    assert.equal(packed[1], version);
    const path = join(root, "dist", packed[2]);
    assert.ok(existsSync(path), `The app asks for ${packed[2]}, which is not in dist/`);
    manifest.dependencies[name] = `file:${path}`;
  }
  writeFileSync(file, JSON.stringify(manifest, null, 2) + "\n");
}

/** What a phone app asks for is not part of `npm install`. */
async function checkNative(app, clients) {
  if (clients.includes("android")) {
    const repository = /https:\/\/raw\.[^"]+/.exec(readFileSync(join(app, "android/settings.gradle.kts"), "utf8"))[0];
    const path = `io/github/mtwichel/hyper-native/${version}/hyper-native-${version}.aar`;
    if (isPublished) assert.ok((await fetch(`${repository}/${path}`, { method: "HEAD" })).ok, `${repository}/${path} is missing`);
    // CI doesn't build it, but a release does.
    else if (existsSync(join(root, "dist/maven"))) assert.ok(existsSync(join(root, "dist/maven", path)), `dist/maven/${path} is missing`);
  }
  if (clients.includes("flutter")) {
    const [, repository, tag] = /url: (\S+)[\s\S]*?ref: (\S+)/.exec(readFileSync(join(app, "flutter/pubspec.yaml"), "utf8"));
    assert.equal(tag, `v${version}`);
    if (isPublished) run("git", ["ls-remote", "--exit-code", "--tags", repository, tag], app);
  }
}

/** An image and a font of the app's own have to load with no change to the build. */
function addFiles(app) {
  writeFileSync(join(app, "web/picture.png"), "picture");
  writeFileSync(join(app, "web/letters.woff2"), "letters");
  appendFileSync(join(app, "web/main.ts"), '\nimport picture from "./picture.png";\ndocument.body.dataset.picture = picture;\n');
  appendFileSync(join(app, "web/app.css"), '\n@font-face { font-family: Letters; src: url("./letters.woff2"); }\n');
  writeFileSync(join(app, "server/test/files.test.ts"), `
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { web } from "hyper-native/web";
import { createApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

test("an imported image and font load", async (t) => {
  execFileSync("node", ["web/build.mjs"]);
  const folder = new URL("../../web/dist", import.meta.url);
  const server = await createApp(new Store()).use(web({ folder })).listen(0);
  t.after(() => server.close());
  const get = (path: string) => fetch(\`http://127.0.0.1:\${(server.address() as AddressInfo).port}\${path}\`);
  for (const [bundle, name, type] of [["main.js", "picture", "image/png"], ["main.css", "letters", "font/woff2"]]) {
    const address = new RegExp(\`/_web/\${name}-\\\\w+\\\\.\\\\w+\`).exec(await (await get(\`/_web/\${bundle}\`)).text());
    assert.ok(address, \`\${bundle} has no address for \${name}\`);
    const file = await get(address[0]);
    assert.equal(file.headers.get("content-type"), type);
    assert.equal(await file.text(), name);
  }
});
`);
}

const folder = mkdtempSync(join(tmpdir(), "new-app-"));
const all = ["ios", "android", "flutter", "web"];
for (const clients of [...all.map((client) => [client]), all]) {
  const app = join(folder, clients.join("-"));
  console.log(`\n== An app with ${clients.join(", ")}`);
  run("node", [join(root, "plugin/skills/new-app/scripts/create.mjs"), "--name", "New App", "--id", "com.example.newapp", "--clients", clients.join(","), "--dir", app]);
  await checkNative(app, clients);
  if (!isPublished) usePacked(app);
  run("npm", ["install", "--no-audit", "--no-fund"], app);
  run("npm", ["test"], app);
  if (clients.includes("web")) {
    addFiles(app);
    run("npm", ["test"], app);
  }
}
rmSync(folder, { recursive: true, force: true });
console.log(`\nNew apps work with ${isPublished ? "the release" : "the packages of"} ${version}.`);
