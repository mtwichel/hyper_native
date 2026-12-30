import { readFile } from "node:fs/promises";
import { extname, join, normalize, sep } from "node:path";
import { fileURLToPath } from "node:url";
import type { Middleware, RawResponse } from "./index.ts";

const knownTypes: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".map": "application/json",
  ".webmanifest": "application/manifest+json",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".gif": "image/gif",
  ".webp": "image/webp",
  ".avif": "image/avif",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
  ".woff": "font/woff",
  ".ttf": "font/ttf",
  ".otf": "font/otf",
};

/**
 * Serves the web client from the same addresses as the screens.
 *
 * Whatever address a browser opens, it gets `index.html` from `folder`, which then asks for the
 * screen at that address. Other files are at `path`. A file with an unknown extension is a 404, so
 * add its type to `types`, such as `{ ".mp3": "audio/mpeg" }`.
 */
export function web({ folder, path = "/_web", types: ownTypes }: { folder: string | URL; path?: string; types?: Record<string, string> }): Middleware {
  const types = { ...knownTypes, ...ownTypes };
  const root = normalize(folder instanceof URL ? fileURLToPath(folder) : folder);

  return async ({ method, url, headers }, next): Promise<RawResponse> => {
    const isPage = headers.accept?.includes("text/html") && !headers["hyper-request"];
    const isFile = url.pathname.startsWith(`${path}/`);
    if ((method !== "GET" && method !== "HEAD") || (!isPage && !isFile)) {
      const response = await next();
      const vary = [response.headers.Vary ?? [], "Accept"].flat().join(", ");
      return { ...response, headers: { ...response.headers, Vary: vary } };
    }
    const file = isFile ? asFile(root, url.pathname.slice(path.length)) : join(root, "index.html");
    const type = file && types[extname(file)];
    const body = type ? await readFile(file).catch(() => undefined) : undefined;
    if (!body) return { status: 404, headers: {} };
    const sent: RawResponse["headers"] = { "Content-Type": type!, "Cache-Control": "no-cache", Vary: "Accept" };
    // Node leaves out the body of a HEAD, so this is all that says how long it is.
    if (method === "HEAD") sent["Content-Length"] = String(body.length);
    return { status: 200, headers: sent, body };
  };
}

/** Undefined for anything outside the folder. */
function asFile(root: string, path: string) {
  try {
    const file = join(root, decodeURIComponent(path));
    if (file.startsWith(root.endsWith(sep) ? root : root + sep) && !file.includes("\0")) return file;
  } catch {
    // Not an address.
  }
}
