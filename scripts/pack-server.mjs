// Compiles server/ into dist/server, and packs that as an npm package. In this repository the
// example uses the TypeScript directly, but Node does not run TypeScript in node_modules.
import { execFileSync } from "node:child_process";
import { cpSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const out = `${root}dist/server`;
const run = (command, args, cwd = root) => execFileSync(command, args, { cwd, stdio: ["ignore", "ignore", "inherit"] });

rmSync(out, { recursive: true, force: true });
run("npx", ["tsc", "-p", "server", "--noEmit", "false", "--declaration", "--rewriteRelativeImportExtensions", "--outDir", out]);
cpSync(`${root}server/src/inspector.html`, `${out}/inspector.html`);
cpSync(`${root}server/README.md`, `${out}/README.md`);
cpSync(`${root}LICENSE`, `${out}/LICENSE`);

const { private: _, exports, ...manifest } = JSON.parse(readFileSync(`${root}server/package.json`, "utf8"));
const built = (path, extension) => path.replace("./src/", "./").replace(/\.ts$/, extension);
manifest.exports = Object.fromEntries(Object.entries(exports).map(([name, path]) => [
  name, { types: built(path, ".d.ts"), default: built(path, ".js") },
]));
writeFileSync(`${out}/package.json`, JSON.stringify(manifest, null, 2) + "\n");
run("npm", ["pack", "--pack-destination", ".."], out);
console.log(`dist/${manifest.name}-${manifest.version}.tgz`);
