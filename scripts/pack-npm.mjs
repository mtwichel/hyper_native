// Compiles server/, web/ and map/web/ into dist/, and packs each as an npm package. In this repository the
// example uses the TypeScript directly, but Node does not run TypeScript in node_modules.
import { execFileSync } from "node:child_process";
import { cpSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const run = (command, args, cwd = root) => execFileSync(command, args, { cwd, stdio: ["ignore", "ignore", "inherit"] });

async function pack(folder, assets) {
  const out = `${root}dist/${folder.replace("/", "-")}`;
  rmSync(out, { recursive: true, force: true });
  run("npx", ["tsc", "-p", folder, "--noEmit", "false", "--declaration", "--rewriteRelativeImportExtensions", "--rootDir", `${folder}/src`, "--outDir", out]);
  for (const asset of assets) cpSync(`${root}${folder}/src/${asset}`, `${out}/${asset}`);
  cpSync(`${root}${folder}/README.md`, `${out}/README.md`);
  cpSync(`${root}LICENSE`, `${out}/LICENSE`);

  const { private: _, scripts: __, devDependencies: ___, exports, bin, ...manifest } = JSON.parse(readFileSync(`${root}${folder}/package.json`, "utf8"));
  const built = (path, extension) => path.replace("./src/", "./").replace(/\.ts$/, extension);
  manifest.exports = Object.fromEntries(Object.entries(exports).map(([name, path]) => [
    name, path.endsWith(".ts") ? { types: built(path, ".d.ts"), default: built(path, ".js") } : built(path),
  ]));
  if (bin) manifest.bin = Object.fromEntries(Object.entries(bin).map(([name, path]) => [name, built(path, ".js")]));
  writeFileSync(`${out}/package.json`, JSON.stringify(manifest, null, 2) + "\n");
  if (folder === "server") {
    // The app has only the packages, and `hyper-native check` has to know which icons are built in.
    const { coreIcons } = await import(`${out}/clients.js`);
    writeFileSync(`${out}/icons.json`, JSON.stringify([...coreIcons()]) + "\n");
  }
  run("npm", ["pack", "--pack-destination", ".."], out);
  console.log(`dist/${manifest.name}-${manifest.version}.tgz`);
}

await pack("server", ["inspector.html"]);
await pack("web", ["style.css"]);
await pack("map/web", ["style.css"]);
