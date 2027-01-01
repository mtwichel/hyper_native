/** Reads what each client registers from its source, so that nothing has to be built. */
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

/** The folder of each client in an app, how its files end, and what they import. */
const kinds = {
  ios: { ending: /\.swift$/, library: "import HyperNative" },
  android: { ending: /\.kt$/, library: "dev.hypernative" },
  flutter: { ending: /\.dart$/, library: "package:hyper_native/" },
  web: { ending: /\.[jt]sx?$/, library: "hyper-native-web" },
};
export type ClientName = keyof typeof kinds;
export const clientNames = Object.keys(kinds) as ClientName[];

const strings = /"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`/;
const comments = /\/\/[^\n]*|\/\*[\s\S]*?\*\//;

export class ClientSource {
  constructor(readonly name: ClientName, private code: string) {
    this.code = code.replace(new RegExp(`${strings.source}|(${comments.source})`, "g"), (all, comment) => (comment ? " " : all));
  }

  /** The names of every `component("…")`, `input("…")` or `icon("…", …)`. Looking up an icon has no second argument. */
  registered(kind: "component" | "icon"): Set<string> {
    const [call, end] = kind === "icon" ? ["icon", ","] : ["(?:component|input)", "[,)]"];
    // Dart may have named arguments first.
    const pattern = new RegExp(`\\b${call}\\(\\s*(?:\\w+:\\s*[\\w.]+,\\s*)*(?:\\w+\\s*=\\s*)?["'\`]([^"'\`\\n]+)["'\`]\\s*${end}`, "g");
    return new Set([...this.code.matchAll(pattern)].map((match) => match[1]));
  }

  /** Whether some names are not written in the call, such as in a loop over a map. */
  hasUnreadable(kind: "component" | "icon"): boolean {
    return new RegExp(`(?<!\\bfunc |\\bfun )\\b${kind === "icon" ? "icon" : "(?:component|input)"}\\(\\s*[A-Za-z_$][\\w.$]*\\s*,`).test(this.code);
  }

  mentions(name: string): boolean {
    return [`"${name}"`, `'${name}'`, `\`${name}\``].some((text) => this.code.includes(text));
  }

  /** The keys of every map whose variable has a name like `variable`. */
  keys(variable: RegExp): Set<string> {
    const names = new Set<string>();
    const start = new RegExp(`\\b_?${variable.source}\\b[^=\\n]*=>?\\s*(?:\\w+(?:<(?:->|[^<>])*>)?)?[[({]`, "g");
    for (const match of this.code.matchAll(start)) {
      const entry = /(?:["']([^"'\n]+)["']|([\w$]+))\s*(?::|to\b)/y;
      const token = new RegExp(`${strings.source}|[^\\s]`, "y");
      let depth = 1;
      let isStart = true;
      for (let at = match.index + match[0].length; depth > 0 && at < this.code.length;) {
        if (/\s/.test(this.code[at])) {
          at++;
          continue;
        }
        entry.lastIndex = token.lastIndex = at;
        const key: RegExpExecArray | null = isStart ? entry.exec(this.code) : null;
        if (key) names.add(key[1] ?? key[2]);
        const [text]: RegExpExecArray = key ?? token.exec(this.code)!;
        if ("[({".includes(text)) depth++;
        if ("])}".includes(text)) depth--;
        isStart = depth === 1 && text === ",";
        at += text.length;
      }
    }
    return names;
  }
}

/** The client in a folder, or undefined if there is none. */
export function readClient(name: ClientName, folder: string): ClientSource | undefined {
  const { ending, library } = kinds[name];
  const code = existsSync(folder) ? readFiles(folder, ending) : "";
  return code.includes(library) ? new ClientSource(name, code) : undefined;
}

function readFiles(folder: string, ending: RegExp): string {
  return readdirSync(folder, { withFileTypes: true }).map((entry) => {
    const path = join(folder, entry.name);
    if (entry.isDirectory()) return /^(\..*|build|dist|node_modules|Pods|DerivedData)$/.test(entry.name) ? "" : readFiles(path, ending);
    return entry.isFile() && ending.test(entry.name) ? readFileSync(path, "utf8") : "";
  }).join("\n");
}

const root = fileURLToPath(new URL("../..", import.meta.url));

/** The library's own clients, in its repository, each with its map package. */
export const readLibrary = () =>
  Object.entries({
    ios: ["swift/Sources", "map/swift/Sources"], android: ["android/hyper/src/main", "map/android/src/main"],
    flutter: ["flutter/lib", "map/flutter/lib"], web: ["web/src", "map/web/src"],
  }).map(([name, folders]) =>
    new ClientSource(name as ClientName, folders.map((folder) => readFiles(join(root, folder), kinds[name as ClientName].ending)).join("\n")));

export const builtInIcons = (client: ClientSource) => client.keys(/\w*[iI]cons/);

/** The icons that every client has. The package has them in a file, since it lacks the clients. */
export function coreIcons(): Set<string> {
  const file = new URL("./icons.json", import.meta.url);
  if (existsSync(file)) return new Set(JSON.parse(readFileSync(file, "utf8")));
  return new Set(readLibrary().flatMap((client) => [...builtInIcons(client)]));
}
