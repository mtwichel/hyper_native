import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../..", import.meta.url));
const { version } = JSON.parse(readFileSync(join(root, "plugin/.claude-plugin/plugin.json"), "utf8"));
const folder = (t) => {
  const path = mkdtempSync(join(tmpdir(), "upgrade-"));
  t.after(() => rmSync(path, { recursive: true }));
  return path;
};
const setVersion = (...args) => spawnSync(process.execPath, [join(root, "plugin/skills/upgrade/scripts/set-version.mjs"), ...args], { encoding: "utf8" });

test("the server and every client of a new app move to another version", (t) => {
  const app = join(folder(t), "app");
  const env = { ...process.env, HYPER_NATIVE_RELEASES: "http://127.0.0.1:1/" };
  execFileSync(process.execPath, [join(root, "plugin/skills/new-app/scripts/create.mjs"), "--name", "New App", "--id", "com.example.newapp", "--clients", "ios,android,web", "--dir", app], { env, stdio: "ignore" });
  mkdirSync(join(app, "flutter"));
  const pubspec = readFileSync(join(root, "plugin/skills/new-app/template/flutter/flutter/pubspec.yaml"), "utf8");
  writeFileSync(join(app, "flutter/pubspec.yaml"), pubspec.replace("__VERSION__", version));

  const parts = (result) => result.stdout.trim().split("\n").map((line) => line.split(" in ")[0]);
  assert.deepEqual(parts(setVersion("--dir", app)), ["server", "web", "ios", "android", "flutter"].map((part) => `${part}: ${version}`));
  setVersion("--dir", app, "--version", "98.7.6");
  assert.deepEqual(parts(setVersion("--dir", app)), ["server", "web", "ios", "android", "flutter"].map((part) => `${part}: 98.7.6`));

  const { dependencies } = JSON.parse(readFileSync(join(app, "package.json"), "utf8"));
  const releases = "https://github.com/mtwichel/hyper_native/releases/download/v98.7.6";
  assert.equal(dependencies["hyper-native"], `${releases}/hyper-native-98.7.6.tgz`);
  assert.equal(dependencies["hyper-native-web"], `${releases}/hyper-native-web-98.7.6.tgz`);
  assert.match(readFileSync(join(app, "android/gradle/libs.versions.toml"), "utf8"), /activity-compose", version = "(?!98)/);
});

test("a client whose version is somewhere else is named", (t) => {
  const app = folder(t);
  mkdirSync(join(app, "flutter"));
  writeFileSync(join(app, "flutter/pubspec.yaml"), "dependencies:\n  hyper_native:\n    path: ../library\n");
  const { status, stderr } = setVersion("--dir", app, "--version", "98.7.6");
  assert.equal(status, 1);
  assert.match(stderr, /flutter: no version found in flutter\/pubspec\.yaml/);
});

test("a release stops if the changelog lacks its version", (t) => {
  const copy = folder(t);
  mkdirSync(join(copy, "scripts"));
  cpSync(join(root, "scripts/release.sh"), join(copy, "scripts/release.sh"));
  const release = (changelog) => {
    writeFileSync(join(copy, "CHANGELOG.md"), changelog);
    execFileSync("git", ["add", "-A"], { cwd: copy });
    execFileSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "commit", "-qm", "x"], { cwd: copy });
    // Without an SDK and without tools it goes no further than the checks.
    return spawnSync("sh", ["scripts/release.sh", "98.7.6"], { cwd: copy, encoding: "utf8", env: { PATH: "/usr/bin:/bin", HOME: copy, ANDROID_HOME: copy } });
  };
  execFileSync("git", ["init", "-qb", "main"], { cwd: copy });
  assert.match(release("## Unreleased\n\n## 98.7.60\n").stderr, /CHANGELOG\.md has no "## 98\.7\.6"/);
  assert.doesNotMatch(release("## Unreleased\n\n## 98.7.6\n").stderr, /CHANGELOG/);
});

test("the changelog has every release", () => {
  const changelog = readFileSync(join(root, "CHANGELOG.md"), "utf8");
  assert.match(changelog, new RegExp(`^## ${version.replaceAll(".", "\\.")}$`, "m"));
});
