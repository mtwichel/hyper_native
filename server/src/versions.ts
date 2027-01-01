/** Reads which version of hyper_native an app's server and each of its clients use. */
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const read = (file: string) => (existsSync(file) ? readFileSync(file, "utf8") : "");
const number = String.raw`(\d+\.\d+\.\d+[\w.-]*)`;
const find = (text: string, pattern: string) => new RegExp(pattern).exec(text)?.[1];

export function isNewer(version: string, than: string): boolean {
  const [a, b] = [version, than].map((each) => each.split(/[.-]/).map(Number));
  const index = [0, 1, 2].find((at) => a[at] !== b[at]);
  return index !== undefined && a[index] > b[index];
}

/** Leaves out a client that is not there, or whose version is not written where `new-app` puts it, such as a branch. */
export function readVersions(folder: string): Map<string, string> {
  const installed = (name: string) => find(read(join(folder, "node_modules", name, "package.json")), `"version": "${number}"`);

  const gradle = ["gradle/libs.versions.toml", "app/build.gradle.kts"].map((file) => read(join(folder, "android", file))).join("\n");
  const module = String.raw`io\.github\.mtwichel:hyper-native`;
  const reference = find(gradle, `${module}",\\s*version\\.ref\\s*=\\s*"([\\w.-]+)"`);

  // Xcode installs the newest patch of the version in the project, and notes it.
  const ios = join(folder, "ios");
  const project = existsSync(ios) ? readdirSync(ios).find((file) => file.endsWith(".xcodeproj")) : undefined;
  const xcode = (file: string) => (project ? read(join(ios, project, file)) : "");
  const wanted = find(xcode("project.pbxproj"), String.raw`hyper_native(?:\.git)?";\s*requirement = \{[^}]*?ersion = "?${number}`);
  const resolved = find(xcode("project.xcworkspace/xcshareddata/swiftpm/Package.resolved"), String.raw`hyper_native(?:\.git)?"[^}]*?"version" : "${number}"`);

  const versions = {
    server: installed("hyper-native"),
    ios: wanted && resolved && isNewer(resolved, wanted) ? resolved : wanted,
    android: find(gradle, `${module}(?:",\\s*version\\s*=\\s*"|:)${number}"`) ?? (reference && find(gradle, `(?:^|\\n)${reference}\\s*=\\s*"${number}"`)),
    flutter: find(read(join(folder, "flutter/pubspec.yaml")), String.raw`\n  hyper_native:\n(?: {4}.*\n)*? +ref: ['"]?v${number}`),
    web: existsSync(join(folder, "web")) ? installed("hyper-native-web") : undefined,
  };
  return new Map(Object.entries(versions).filter((entry): entry is [string, string] => entry[1] !== undefined));
}

/** What to tell the developer, if a client's version is not the server's. */
export function describeMismatch(versions: Map<string, string>): string | undefined {
  const server = versions.get("server");
  const others = [...versions].filter(([, version]) => version !== server);
  if (!server || !others.length) return undefined;
  return `Warning: the server uses hyper_native ${server}, but ${others.map(([name, version]) => `${name} uses ${version}`).join(", ")}.
Use one version everywhere. The plugin's upgrade skill can do that.`;
}
