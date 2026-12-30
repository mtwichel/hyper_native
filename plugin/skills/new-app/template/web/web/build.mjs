// Bundles the web app into dist/, which the server serves. Pass --watch to do so after every change.
import { cpSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { context } from "esbuild";

const here = fileURLToPath(new URL(".", import.meta.url));
// Import one of these to get its address, or use it with url() in CSS.
const files = [".svg", ".png", ".jpg", ".jpeg", ".gif", ".webp", ".avif", ".woff2", ".woff", ".ttf", ".otf"];
const build = await context({
  absWorkingDir: here,
  entryPoints: ["main.ts"],
  outdir: "dist",
  // Where the server's web() has them.
  publicPath: "/_web",
  loader: Object.fromEntries(files.map((extension) => [extension, "file"])),
  bundle: true,
  minify: true,
  sourcemap: true,
  format: "esm",
  target: "es2023",
  logLevel: "info",
});
await build.rebuild();
cpSync(`${here}index.html`, `${here}dist/index.html`);
if (process.argv.includes("--watch")) await build.watch();
else await build.dispose();
