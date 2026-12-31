#!/usr/bin/env node
// Creates an app from ../template: a server, and the clients you choose, wired to each other.
// node create.mjs --name "Trip Notes" --id com.example.tripnotes --dir ./trip-notes --clients ios,android
import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const here = dirname(fileURLToPath(import.meta.url));
const { version } = JSON.parse(readFileSync(join(here, "../../../.claude-plugin/plugin.json"), "utf8"));

const fail = (message) => {
  console.error(message);
  process.exit(1);
};

const { values } = parseArgs({
  options: {
    name: { type: "string" }, id: { type: "string" }, dir: { type: "string" },
    clients: { type: "string" }, port: { type: "string", default: "4100" },
  },
});
const { name, id, port } = values;
if (!name || !id || !values.clients) fail('Usage: create.mjs --name "Trip Notes" --id com.example.tripnotes --clients ios,android,flutter,web [--dir path] [--port 4100]');
if (!/^[A-Za-z][A-Za-z0-9 ]*$/.test(name)) fail("--name: use letters, digits and spaces, starting with a letter. You can change what users see later.");
if (!/^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)+$/.test(id)) fail("--id: use lowercase parts joined by dots, such as com.example.tripnotes.");
if (!/^\d{4,5}$/.test(port)) fail("--port: use a number such as 4100.");
const clients = values.clients.split(",").map((client) => client.trim());
for (const client of clients) if (!["ios", "android", "flutter", "web"].includes(client)) fail(`--clients: unknown client "${client}".`);

const words = name.trim().split(/ +/);
const slug = words.join("-").toLowerCase();
const dir = resolve(values.dir ?? slug);
if (existsSync(dir) && readdirSync(dir).some((file) => file !== ".git")) fail(`${dir} is not empty.`);

// The variables let you try an unreleased copy of the library.
const repository = "https://github.com/mtwichel/hyper_native";
const replacements = {
  __NAME__: name.trim(),
  __ID__: id,
  __PORT__: port,
  __SLUG__: slug,
  __DART__: slug.replaceAll("-", "_"),
  __TARGET__: words.map((word) => word[0].toUpperCase() + word.slice(1)).join(""),
  __VERSION__: version,
  __GIT__: process.env.HYPER_NATIVE_GIT ?? `${repository}.git`,
  __NPM__: process.env.HYPER_NATIVE_NPM ?? `${repository}/releases/download/v${version}/hyper-native-${version}.tgz`,
  __NPM_WEB__: process.env.HYPER_NATIVE_WEB ?? `${repository}/releases/download/v${version}/hyper-native-web-${version}.tgz`,
  __MAVEN__: process.env.HYPER_NATIVE_MAVEN ?? "https://raw.githubusercontent.com/mtwichel/hyper_native/maven",
  __CLIENTS__: clients.map((client) => `\`${client}/\``).join(", "),
  __RUN__: clients.map((client) => (client === "web" ? `open http://localhost:${port} in a browser` : `\`./${client}/run.sh\``)).join(" or "),
};
const fill = (text) => text.replace(/__[A-Z_]+?__/g, (token) => replacements[token] ?? token);

function copy(from, to) {
  for (const file of readdirSync(from)) {
    const source = join(from, file);
    const target = join(to, file === "gitignore" ? ".gitignore" : fill(file));
    if (statSync(source).isDirectory()) copy(source, target);
    else {
      mkdirSync(to, { recursive: true });
      const data = readFileSync(source);
      writeFileSync(target, file.endsWith(".jar") ? data : fill(data.toString("utf8")));
      chmodSync(target, statSync(source).mode);
    }
  }
}

/** The newest release, or undefined if GitHub does not say so in time. The request has nothing about the user or the app. */
async function newestVersion() {
  try {
    // It redirects to the release's own page, whose address has the version.
    const response = await fetch(process.env.HYPER_NATIVE_RELEASES ?? `${repository}/releases/latest`, {
      method: "HEAD", redirect: "manual", headers: { "user-agent": "hyper-native" }, signal: AbortSignal.timeout(3000),
    });
    return /\/v(\d+\.\d+\.\d+)$/.exec(response.headers.get("location") ?? "")?.[1];
  } catch {
    return undefined;
  }
}

/** Whether this is a checkout whose plugin is no longer the one in the release. */
function isAhead() {
  try {
    execFileSync("git", ["diff", "--quiet", `v${version}`, "--", "."], { cwd: join(here, "../../.."), stdio: "ignore" });
    return false;
  } catch (error) {
    // Anything else means that there is no such tag here, as in an installed plugin.
    return error.status === 1;
  }
}

/** Stops if the result lacks `expected`, since another version of Flutter may write other files. */
function edit(path, expected, change) {
  const file = join(dir, path);
  const after = change(readFileSync(file, "utf8"));
  if (!after.includes(expected)) fail(`Could not add ${expected} to ${path}. This version of Flutter may create it differently.`);
  writeFileSync(file, after);
}

const has = (command) => {
  try {
    execFileSync("which", [command], { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
};

/** Flutter writes its own platform folders, which then need a few changes. */
function createFlutter() {
  const folder = join(dir, "flutter");
  mkdirSync(folder, { recursive: true });
  writeFileSync(join(folder, ".fvmrc"), readFileSync(join(here, "../template/flutter/flutter/.fvmrc")));
  const flutter = has("fvm") ? ["fvm", "flutter"] : ["flutter"];
  const run = (...args) => execFileSync(flutter[0], [...flutter.slice(1), ...args], { cwd: folder, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
  const [major, minor] = JSON.parse(run("--version", "--machine").match(/\{[\s\S]*\}/)[0]).frameworkVersion.split(".").map(Number);
  if (major < 3 || (major === 3 && minor < 47)) fail(`Flutter ${major}.${minor} is too old. Install 3.47 or later, or FVM.`);
  const organization = id.split(".").slice(0, -1).join(".");
  run("create", "--empty", "--platforms", "ios,android", "--org", organization, "--project-name", replacements.__DART__, ".");
  // The lock file is from before the app has its dependencies.
  for (const file of ["README.md", "pubspec.lock"]) rmSync(join(folder, file), { force: true });
}

function finishFlutter() {
  edit("flutter/android/app/src/main/AndroidManifest.xml", "android.permission.INTERNET", (xml) => xml
    .replace(/android:label="[^"]*"/, `android:label="${replacements.__NAME__}"`)
    .replace("    <application", '    <uses-permission android:name="android.permission.INTERNET"/>\n    <application'));
  edit("flutter/android/app/src/main/AndroidManifest.xml", "android:autoVerify", (xml) => xml
    .replace("</activity>", `    <!-- Links to the server. Put its host here: see ${repository}/blob/main/docs/links.md -->
            <intent-filter android:autoVerify="true">
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="https" android:host="localhost"/>
            </intent-filter>
        $&`));
  edit("flutter/ios/Runner/Info.plist", `<string>${replacements.__NAME__}</string>`, (xml) => xml
    .replace(/(<key>CFBundleDisplayName<\/key>\s*<string>)[^<]*/, `$1${replacements.__NAME__}`));
  // Flutter makes up an id from the project's name, and it is hard to change after a release.
  edit("flutter/android/app/build.gradle.kts", `applicationId = "${id}"`, (text) => text
    .replace(/applicationId = "[^"]*"/, `applicationId = "${id}"`));
  edit("flutter/ios/Runner.xcodeproj/project.pbxproj", `PRODUCT_BUNDLE_IDENTIFIER = ${id};`, (text) => text
    .replace(/(PRODUCT_BUNDLE_IDENTIFIER = )[\w.-]*?(\.RunnerTests)?;/g, (_, key, tests = "") => `${key}${id}${tests};`));
  // Without this, iOS never restores the user's place.
  edit("flutter/ios/Runner/Base.lproj/Main.storyboard", "restorationIdentifier", (xml) => xml
    .replace("<viewController id=", '<viewController restorationIdentifier="flutter" id='));
}

/** The server serves the web client, so it changes too. */
function finishWeb() {
  edit("package.json", "hyper-native-web", (text) => {
    const json = JSON.parse(text);
    json.scripts.dev = `node web/build.mjs && (node web/build.mjs --watch & ${json.scripts.dev})`;
    json.scripts.start = `node web/build.mjs && ${json.scripts.start}`;
    json.scripts.check += " && tsc --noEmit -p web";
    json.dependencies = { esbuild: "^0.28.0", ...json.dependencies, "hyper-native-web": replacements.__NPM_WEB__ };
    return JSON.stringify(json, null, 2) + "\n";
  });
  edit("server/src/main.ts", "app.use(web(", (text) => text
    .replace('from "hyper-native/inspector";\n', '$&import { web } from "hyper-native/web";\n')
    .replace("await app.listen", 'app.use(web({ folder: new URL("../../web/dist", import.meta.url) }));\n$&'));
}

// Before anything that would keep the answer waiting, such as `flutter create`.
const newest = await newestVersion();
if (isAhead()) {
  console.warn(`Warning: this copy of the plugin has changed since release ${version}, which the app will install.
Its skills and templates may use what that release lacks. Use the plugin from the tag v${version} instead.`);
}
mkdirSync(dir, { recursive: true });
if (clients.includes("flutter")) createFlutter();
copy(join(here, "../template/base"), dir);
for (const client of clients) copy(join(here, "../template", client), dir);
if (clients.includes("flutter")) finishFlutter();
if (clients.includes("web")) finishWeb();
if (clients.includes("android")) {
  const kotlin = join(dir, "android/app/src/main/kotlin");
  mkdirSync(join(kotlin, ...id.split(".")), { recursive: true });
  renameSync(join(kotlin, "MainActivity.kt"), join(kotlin, ...id.split("."), "MainActivity.kt"));
}

console.log(`Created ${name} in ${relative(process.cwd(), dir) || "."}, with hyper_native ${version}.
Next: npm install, npm test, npm run dev, then ${clients.map((client) => (client === "web" ? `http://localhost:${port}` : `./${client}/run.sh`)).join(" or ")}`);

if (newest?.localeCompare(version, "en", { numeric: true }) > 0) {
  console.warn(`
Warning: hyper_native ${newest} is out, and this plugin has ${version}. To start on the newest version, delete the new app, run
  claude plugin marketplace update hyper-native
  claude plugin update hyper-native@hyper-native
then restart Claude Code and create the app again.`);
}
