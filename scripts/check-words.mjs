// Finds words of the client that docs/words.md lacks, or that are not the same in every client.
import { readFileSync } from "node:fs";

const files = {
  SwiftUI: ["swift/Sources/HyperNative/Core/Words.swift", /^\s*public var (\w+)\b[^=]*=\s*(.*)$/],
  Compose: ["android/hyper/src/main/kotlin/dev/hypernative/core/HyperWords.kt", /^\s*val (\w+)\b[^=]*?(?:->[^=]*)?=\s*(.*)$/],
  Flutter: ["flutter/lib/src/core/words.dart", /^\s*this\.(\w+)\s*=\s*(.*)$/],
  web: ["web/src/core/words.ts", /^ {2}(\w+):\s*(["'`(].*)$/],
};
const root = new URL("..", import.meta.url);
const read = (file) => readFileSync(new URL(file, root), "utf8");

/** The English of a word, or null if it takes something and is a function. */
function english(value) {
  const quoted = /^(["'])((?:\\.|(?!\1).)*)\1,?$/.exec(value.trim());
  return quoted && !/\$[\w{]|\\\(/.test(quoted[2]) ? quoted[2].replace(/\\(['"])/g, "$1") : null;
}

const documented = new Map(
  [...read("docs/words.md").matchAll(/^\| `(\w+)(\([^)]*\))?` \| (.*?) \| (.*?) \|$/gm)].map(([, name, takes, text, clients]) => [
    name, { text: takes ? null : text, clients: clients === "all" ? Object.keys(files) : clients.split(", ") },
  ]),
);
const problems = [];
for (const [client, [file, pattern]] of Object.entries(files)) {
  const found = new Map(read(file).split("\n").flatMap((line) => {
    const match = pattern.exec(line);
    return match ? [[match[1], english(match[2])]] : [];
  }));
  if (process.argv.includes("--list")) console.log(client, JSON.stringify(Object.fromEntries(found)));
  for (const [name, text] of found) {
    const entry = documented.get(name);
    if (!entry?.clients.includes(client)) problems.push(`docs/words.md doesn't say that ${client} has \`${name}\``);
    // A screen reader makes its own sentence of some, so they may have a variant for each.
    else if (text === null ? entry.text !== null : !entry.text?.split(" / ").includes(text)) problems.push(`\`${name}\` is ${JSON.stringify(text)} in ${client}, and ${JSON.stringify(entry.text)} in docs/words.md`);
  }
  for (const [name, { clients }] of documented) {
    if (clients.includes(client) && !found.has(name)) problems.push(`docs/words.md says that ${client} has \`${name}\`, which it lacks`);
  }
}
if (problems.length) {
  console.error(problems.join("\n"));
  process.exit(1);
}
