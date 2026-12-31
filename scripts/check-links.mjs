// Finds links and anchors of the built documentation that lead nowhere.
import { existsSync, globSync, readFileSync } from "node:fs";

const base = "/hyper_native/";
const pages = new Map(globSync("docs/dist/**/*.html").map((file) => [file, readFileSync(file, "utf8")]));
const problems = new Set();
for (const [file, html] of pages) {
  const own = base + file.slice("docs/dist/".length).replace(/index\.html$/, "");
  for (const [, link] of html.matchAll(/<(?:a|iframe|img|link|script)\b[^>]*?\s(?:href|src)="([^"]+)"/g)) {
    if (/^[a-z]+:/.test(link)) continue;
    const { pathname, hash } = new URL(link, `http://site${own}`);
    const target = `docs/dist/${pathname.slice(base.length)}${pathname.endsWith("/") ? "index.html" : ""}`;
    if (!pathname.startsWith(base) || !existsSync(target)) problems.add(`${file}: ${link}`);
    else if (hash && !pages.get(target)?.includes(`id="${decodeURIComponent(hash.slice(1))}"`)) problems.add(`${file}: ${link} has no such place`);
  }
}
if (!pages.size) problems.add("There is nothing in docs/dist. Build it first.");
if (problems.size) {
  console.error([...problems].join("\n"));
  process.exit(1);
}
console.log(`Every link in ${pages.size} pages leads somewhere.`);
