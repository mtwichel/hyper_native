import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { describeMismatch, isNewer, readVersions } from "../../server/src/versions.ts";

const run = promisify(execFile);
const root = fileURLToPath(new URL("../..", import.meta.url));
const { version } = JSON.parse(readFileSync(join(root, "plugin/.claude-plugin/plugin.json"), "utf8"));

function folder(t) {
  const path = mkdtempSync(join(tmpdir(), "versions-"));
  t.after(() => rmSync(path, { recursive: true }));
  return path;
}

/** Creates an app, asks `answer` for the newest release, and returns what the script printed. */
async function create(t, answer, clients = "ios,android,web") {
  const requests = [];
  const server = createServer((request, response) => {
    requests.push(request);
    answer(response);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => server.close().closeAllConnections());
  const app = join(folder(t), "app");
  const start = Date.now();
  const { stdout, stderr } = await run(process.execPath, [
    join(root, "plugin/skills/new-app/scripts/create.mjs"), "--name", "Secret Plan", "--id", "com.example.secretplan", "--clients", clients, "--dir", app,
  ], { env: { ...process.env, HYPER_NATIVE_RELEASES: `http://127.0.0.1:${server.address().port}/releases/latest` } });
  return { app, stdout, stderr, requests, seconds: (Date.now() - start) / 1000 };
}
const release = (tag) => (response) => response.writeHead(302, { location: `https://example.com/releases/tag/v${tag}` }).end();

test("a newer release is named, with how to get it", async (t) => {
  const { stdout, stderr, requests } = await create(t, release("99.10.0"));
  assert.match(stdout, /Created Secret Plan/);
  assert.match(stderr, new RegExp(`hyper_native 99\\.10\\.0 is out, and this plugin has ${version.replaceAll(".", "\\.")}`));
  assert.match(stderr, /claude plugin update hyper-native@hyper-native/);

  assert.equal(requests.length, 1);
  const [{ method, url, headers }] = requests;
  assert.equal(`${method} ${url}`, "HEAD /releases/latest");
  assert.equal(headers["user-agent"], "hyper-native");
  assert.doesNotMatch(JSON.stringify(headers), /secret|cookie|authorization/i);
});

test("the same release, or an older one, is not mentioned", async (t) => {
  for (const tag of [version, "0.0.9"]) assert.doesNotMatch((await create(t, release(tag))).stderr, /is out/);
});

test("without an answer the app is created all the same", async (t) => {
  for (const answer of [(response) => response.destroy(), (response) => response.writeHead(500).end(), () => {}]) {
    const { stdout, stderr, seconds } = await create(t, answer);
    assert.match(stdout, /Created Secret Plan/);
    assert.doesNotMatch(stderr, /is out|Error/);
    assert.ok(seconds < 6, `${seconds} seconds`);
  }
});

/** What `npm install` and Flutter add to a new app. */
function install(app, files) {
  for (const [name, text] of Object.entries(files)) {
    mkdirSync(dirname(join(app, name)), { recursive: true });
    writeFileSync(join(app, name), text);
  }
}

test("npm run dev says when a client's version is not the server's", async (t) => {
  const { app } = await create(t, release(version));
  const manifest = (version) => JSON.stringify({ version }, null, 2);
  const pubspec = readFileSync(join(root, "plugin/skills/new-app/template/flutter/flutter/pubspec.yaml"), "utf8").replace("__VERSION__", version);
  install(app, {
    "node_modules/hyper-native/package.json": manifest(version), "node_modules/hyper-native-web/package.json": manifest(version),
    "flutter/pubspec.yaml": pubspec,
  });
  assert.match(JSON.parse(readFileSync(join(app, "package.json"), "utf8")).scripts.dev, /hyper-native versions && INSPECT=1 tsx watch/);
  assert.deepEqual(Object.fromEntries(readVersions(app)), { server: version, ios: version, android: version, flutter: version, web: version });
  assert.equal(describeMismatch(readVersions(app)), undefined);

  install(app, { "node_modules/hyper-native/package.json": manifest("99.0.0") });
  assert.match(describeMismatch(readVersions(app)), new RegExp(`server uses hyper_native 99\\.0\\.0, but ios uses ${version}, android uses ${version}, flutter uses ${version}, web uses ${version}\\.`));
});

test("the patch that Xcode installed counts, and a version that can't be read does not", async (t) => {
  const { app } = await create(t, release(version), "ios");
  const patch = version.replace(/\d+$/, "99");
  install(app, {
    "node_modules/hyper-native/package.json": JSON.stringify({ version }, null, 2),
    "ios/SecretPlan.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved": `{
  "pins" : [
    {
      "identity" : "hyper_native",
      "location" : "https://github.com/mtwichel/hyper_native.git",
      "state" : {
        "revision" : "abc",
        "version" : "${patch}"
      }
    }
  ]
}`,
    "flutter/pubspec.yaml": "dependencies:\n  hyper_native:\n    path: ../library\n  other:\n    git:\n      ref: v9.9.9\n",
  });
  assert.deepEqual(Object.fromEntries(readVersions(app)), { server: version, ios: patch });
});

test("versions are compared as numbers", () => {
  assert.ok(isNewer("0.10.0", "0.9.9"));
  assert.ok(!isNewer("0.9.9", "0.10.0"));
  assert.ok(!isNewer("1.2.3", "1.2.3"));
});
