import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import type { Middleware, RawRequest, RawResponse } from "./index.ts";

interface Exchange {
  id: number;
  /** Milliseconds since 1970. */
  at: number;
  /** How long the server took, in milliseconds. */
  took: number;
  method: string;
  path: string;
  request: { headers: RawRequest["headers"]; body: string };
  response: RawResponse;
}

/**
 * Keeps the latest requests and responses in memory, and shows them live at `path`.
 *
 * It shows everything users send but where they are, passwords included, so use it in development only.
 */
export function inspector({ path = "/_inspect", limit = 200 } = {}): Middleware {
  // Tells an open page that the server restarted and ids start over.
  const run = randomUUID();
  const exchanges: Exchange[] = [];
  let lastId = 0;

  return async (request, next) => {
    const { method, url, headers, body } = request;
    if (url.pathname === path) {
      const page = readFileSync(new URL("./inspector.html", import.meta.url), "utf8");
      return { status: 200, headers: { "Content-Type": "text/html; charset=utf-8" }, body: page };
    }
    if (url.pathname === `${path}/exchanges`) {
      const after = url.searchParams.get("run") === run ? Number(url.searchParams.get("after")) : 0;
      const news = exchanges.filter((exchange) => exchange.id > after);
      return {
        status: 200,
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
        body: JSON.stringify({ run, exchanges: news }),
      };
    }

    const at = Date.now();
    const start = performance.now();
    const response = await next();
    const took = performance.now() - start;
    // A file of the web client.
    if (response.body instanceof Uint8Array) return response;
    // Where the user is is kept nowhere, not even here.
    const isPlace = headers["hyper-location"]?.toString().startsWith("granted");
    const shown = isPlace ? { ...headers, "hyper-location": "granted; (not kept)" } : headers;
    exchanges.push({ id: ++lastId, at, took, method, path: url.pathname + url.search, request: { headers: shown, body }, response });
    if (exchanges.length > limit) exchanges.shift();
    return response;
  };
}
