import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { checkApp, checkLibrary, ServerSource } from "../../server/src/check.ts";
import { builtInIcons, ClientSource, readLibrary } from "../../server/src/clients.ts";

const root = fileURLToPath(new URL("../..", import.meta.url));

/** An app with these files, whose server has these own tags and this markup. */
function app(t, { tags = "", views = "", ...files }) {
  const folder = mkdtempSync(join(tmpdir(), "check-"));
  t.after(() => rmSync(folder, { recursive: true }));
  symlinkSync(join(root, "node_modules"), join(folder, "node_modules"));
  const all = {
    "package.json": '{ "type": "module" }',
    "tsconfig.json": `{
      "compilerOptions": { "module": "NodeNext", "strict": true, "skipLibCheck": true, "types": ["node"], "jsx": "react-jsx", "jsxImportSource": "hyper-native" },
      "include": ["server"]
    }`,
    "server/src/components.d.ts": `import type { Control } from "hyper-native";
declare module "hyper-native/jsx-runtime" { namespace JSX { interface IntrinsicElements {
${tags}
} } }`,
    "server/src/views.tsx": views || "export {};",
    ...files,
  };
  for (const [name, text] of Object.entries(all)) {
    mkdirSync(dirname(join(folder, name)), { recursive: true });
    writeFileSync(join(folder, name), text);
  }
  return folder;
}

const ios = (code) => ({ "ios/App/App.swift": `import HyperNative\n${code}` });
const android = (code) => ({ "android/app/src/Main.kt": `import dev.hypernative.ui.Registry\n${code}` });
const flutter = (code) => ({ "flutter/lib/main.dart": `import 'package:hyper_native/hyper_native.dart';\n${code}` });
const web = (code) => ({ "web/main.ts": `import { Registry } from "hyper-native-web";\n${code}` });

test("a component that some clients lack is named with those clients", (t) => {
  const folder = app(t, {
    tags: '"trip-card": Control;\n"star-rating": Control;',
    ...ios('registry.component("trip-card") { node in }\nregistry.input("star-rating", default: { _ in "0" }) { node in }'),
    ...android('component("trip-card", handlesTaps = true) { }\n// input("star-rating") { }'),
    ...flutter("..component(handlesTaps: true, 'trip-card', (context, node) => x)\n..input(\n  'star-rating',\n  initial: (_) => '0', y)"),
    ...web('registry.component("trip-cart", draw).input("star-rating", stars, () => "0");'),
  });
  assert.deepEqual(checkApp(folder), [
    'The component "trip-card" (server/src/components.d.ts:3) is not registered in web.',
    'The component "star-rating" (server/src/components.d.ts:4) is not registered in android.',
  ]);
});

test("clients that the app does not have are skipped", (t) => {
  const folder = app(t, { tags: '"trip-card": Control;', ...ios('registry.component("trip-card") { }'), "web/index.ts": "// Our website, without hyper_native" });
  assert.deepEqual(checkApp(folder), []);
});

test("@missing says which clients lack a component on purpose", (t) => {
  const tags = `/** @missing web: it shows the fallback */\n"seat-map": Control;\n/**\n * Only for old apps.\n * @missing\n */\n"old-map": Control;`;
  assert.deepEqual(checkApp(app(t, { tags, ...ios(""), ...web("") })), [
    'The component "seat-map" (server/src/components.d.ts:4) is not registered in ios.',
  ]);
});

test("an icon in the markup has to be built in or registered", (t) => {
  const views = `
interface Place { icon: string; name: string }
const places: Place[] = [{ icon: "tent", name: "not-an-icon" }];
const kinds = { raft: "raft", sled: "sled" } as const;
const Row = ({ symbol = "boat" }: { symbol?: string }) => <item title="x" icon={symbol} />;
export const View = ({ on, kind }: { on: string; kind: "raft" | "sled" }) => (
  <list>
    <icon name="plane" />
    <button label="x" icon={on === "yes" ? "heart" : "canoe"} />
    <item title="x" icon={kinds[kind]} />
    {places.map((place) => <chip icon={place.icon}>{place.name}</chip>)}
    <Row symbol="bike" />
  </list>
);`;
  const folder = app(t, { views, ...ios('registry.icon("plane", systemName: "airplane")\nnode.icon("canoe")'), ...web('.icon("plane", "M0").icon("canoe", canoe)') });
  const lacking = checkApp(folder).map((line) => /"(.+)" \(.+:\d+\) .+ in (.+)\./.exec(line).slice(1).join(" "));
  assert.deepEqual(lacking.sort(), ["bike ios, web", "boat ios, web", "canoe ios", "raft ios, web", "sled ios, web", "tent ios, web"]);
});

test("names that are registered in a loop count when the client has them", (t) => {
  const views = 'export const View = () => <list><icon name="plane" /><icon name="raft" /></list>;';
  const loop = 'for (name, symbol) in ["plane": "airplane"] { registry.icon(name, systemName: symbol) }';
  assert.deepEqual(checkApp(app(t, { views, ...ios(loop) })), ['The icon "raft" (server/src/views.tsx:1) is not registered in ios.']);
});

test("the library's clients have the same components and icons, and a gap is found", () => {
  const server = new ServerSource(join(root, "server"));
  const clients = readLibrary();
  assert.deepEqual(checkLibrary(server, clients), []);
  for (const client of clients) {
    assert.ok(builtInIcons(client).has("question"), client.name);
    const others = clients.filter((each) => each !== client);
    const without = (name) => {
      const code = client.code.replaceAll(new RegExp(`(["'])${name}\\1`, "g"), "$1gone$1").replaceAll(`  ${name}:`, "  gone:");
      return checkLibrary(server, [...others, new ClientSource(client.name, code)]).join("\n");
    };
    // One that is registered, one that is part of another, and an icon.
    for (const name of ["component \"stepper", "component \"swipe-actions", "icon \"receipt"]) {
      assert.match(without(name.split('"')[1]), new RegExp(`The ${name}" .+ is not registered in ${client.name}\\.`));
    }
  }
});
