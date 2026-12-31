import { createServer, type IncomingMessage, type Server } from "node:http";
import { Readable } from "node:stream";

/**
 * Gives what arrives at a port to a `fetch`, as standard requests. `refuse` hears of a method that the
 * standard doesn't allow, such as TRACE.
 */
export function listen(
  fetch: (request: Request) => Promise<Response>, port: number, host: string, refuse: (method: string, path: string) => Response,
): Promise<Server> {
  const server = createServer(async (incoming, outgoing) => {
    const method = incoming.method ?? "GET";
    const url = addressOf(incoming.url);
    const response = /^(TRACE|TRACK|CONNECT)$/.test(method)
      ? refuse(method, new URL(url).pathname) : await fetch(requestFrom(incoming, method, url));
    const { "set-cookie": _, ...headers } = Object.fromEntries(response.headers);
    const cookies = response.headers.getSetCookie();
    outgoing.writeHead(response.status, { ...headers, ...(cookies.length ? { "Set-Cookie": cookies } : {}) });
    outgoing.end(new Uint8Array(await response.arrayBuffer()));
  });
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, () => resolve(server));
  });
}

function requestFrom(incoming: IncomingMessage, method: string, url: string) {
  const headers = Object.entries(incoming.headers).flatMap(([name, value]) => [value ?? []].flat().map((each): [string, string] => [name, each]));
  // The standard has no body for these two. Node drops it.
  const body = method === "GET" || method === "HEAD" ? undefined : (Readable.toWeb(incoming) as ReadableStream<Uint8Array>);
  return new Request(url, { method, headers, body, duplex: "half" } as RequestInit);
}

/** The path, also if it begins with two slashes, or if a proxy sends the whole address. */
function addressOf(target = "/") {
  const path = target.replace(/^https?:\/\/[^/?#]*/i, "");
  return `http://localhost${path.startsWith("/") ? "" : "/"}${path}`;
}
