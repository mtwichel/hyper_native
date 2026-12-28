// Bundles the web app into dist/, which the server serves. Pass --watch to do so after every change.
import { cpSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { context } from "esbuild";

const here = fileURLToPath(new URL(".", import.meta.url));
const build = await context({
  absWorkingDir: here,
  entryPoints: ["src/main.ts"],
  outdir: "dist",
  bundle: true,
  minify: true,
  sourcemap: true,
  format: "esm",
  target: "es2023",
  logLevel: "info",
});
await build.rebuild();
for (const file of ["index.html", "icon.svg"]) cpSync(`${here}${file}`, `${here}dist/${file}`);
if (process.argv.includes("--watch")) await build.watch();
else await build.dispose();
