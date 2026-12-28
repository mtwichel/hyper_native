import { createServer, type IncomingHttpHeaders, type IncomingMessage, type Server } from "node:http";
import { Markup } from "./jsx-runtime.ts";

export { Markup, type Child, type Control } from "./jsx-runtime.ts";

const contentType = "application/vnd.hyper+xml; charset=utf-8";
const maxBodyBytes = 1_000_000;

export interface Request {
  path: string;
  /** Values from the route's `:name` parts. */
  params: Record<string, string>;
  query: URLSearchParams;
  form: URLSearchParams;
  headers: IncomingHttpHeaders;
}

export interface ReplyOptions {
  status?: number;
  /** Cache groups this response belongs to. */
  groups?: string[];
  /** Cache groups that this change makes out of date. */
  invalidates?: string[];
  close?: "screen" | "sheet" | "root";
  tab?: string;
  /** For example `push /orders/7`. */
  open?: `${"push" | "sheet" | "cover" | "replace"} /${string}`;
}

export interface Reply extends ReplyOptions {
  markup?: Markup;
}

/** Markup with a status, cache groups or navigation. */
export const reply = (markup: Markup | undefined, options: ReplyOptions = {}): Reply => ({ markup, ...options });

/** A request as it arrived, before any route has seen it. */
export interface RawRequest {
  method: string;
  url: URL;
  headers: IncomingHttpHeaders;
  body: string;
}

/** A response as it will be sent. */
export interface RawResponse {
  status: number;
  headers: Record<string, string>;
  body?: string;
}

/** Runs around every request. It can answer by itself, or change what `next` returns. */
export type Middleware = (request: RawRequest, next: () => Promise<RawResponse>) => RawResponse | Promise<RawResponse>;

type Handler = (request: Request) => Markup | Reply | Promise<Markup | Reply>;
type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";

export class HyperServer {
  private middleware: Middleware[] = [];
  private routes: { method: Method; parts: string[]; handler: Handler }[] = [];

  get = (path: string, handler: Handler) => this.add("GET", path, handler);
  post = (path: string, handler: Handler) => this.add("POST", path, handler);
  put = (path: string, handler: Handler) => this.add("PUT", path, handler);
  patch = (path: string, handler: Handler) => this.add("PATCH", path, handler);
  delete = (path: string, handler: Handler) => this.add("DELETE", path, handler);

  /** The first one added is the outermost. */
  use(middleware: Middleware) {
    this.middleware.push(middleware);
    return this;
  }

  private add(method: Method, path: string, handler: Handler) {
    this.routes.push({ method, parts: path.split("/"), handler });
    return this;
  }

  /** The first route that matches, in the order they were added. */
  private match(method: string, path: string) {
    const parts = path.split("/");
    for (const route of this.routes) {
      if (route.method !== method || route.parts.length !== parts.length) continue;
      const params: Record<string, string> = {};
      const matches = route.parts.every((part, i) => {
        if (!part.startsWith(":")) return part === parts[i];
        params[part.slice(1)] = decodeURIComponent(parts[i]);
        return true;
      });
      if (matches) return { handler: route.handler, params };
    }
  }

  /** Runs the route, and turns its answer into HTTP. */
  private async respond({ method, url, headers, body }: RawRequest): Promise<RawResponse> {
    let result: Reply;
    try {
      const route = this.match(method, url.pathname);
      if (!route) result = { status: 404 };
      else {
        const { pathname: path, searchParams: query } = url;
        const answer = await route.handler({ path, params: route.params, query, form: new URLSearchParams(body), headers });
        result = answer instanceof Markup ? { markup: answer } : answer;
      }
    } catch (error) {
      console.error(error);
      result = { status: 500 };
    }

    const sent: Record<string, string> = { "Cache-Control": "no-cache" };
    if (result.groups) sent["Cache-Groups"] = quoted(result.groups);
    if (result.invalidates) sent["Cache-Group-Invalidation"] = quoted(result.invalidates);
    if (result.close) sent["Nav-Close"] = result.close;
    if (result.tab) sent["Nav-Tab"] = result.tab;
    if (result.open) sent["Nav-Open"] = result.open;
    if (result.markup) sent["Content-Type"] = contentType;
    const status = result.status ?? (result.markup ? 200 : 204);
    console.log(`${method} ${url.pathname}${url.search} ${status}`);
    return { status, headers: sent, body: result.markup?.xml };
  }

  listen(port: number, host = "127.0.0.1"): Promise<Server> {
    const server = createServer(async (incoming, outgoing) => {
      let response: RawResponse;
      try {
        const body = await read(incoming);
        if (body === undefined) response = { status: 413, headers: {} };
        else {
          const url = new URL(incoming.url ?? "/", "http://localhost");
          const request = { method: incoming.method ?? "GET", url, headers: incoming.headers, body };
          const run = this.middleware.reduceRight<() => Promise<RawResponse>>(
            (next, middleware) => async () => middleware(request, next),
            () => this.respond(request),
          );
          response = await run();
        }
      } catch (error) {
        console.error(error);
        response = { status: 500, headers: {} };
      }
      outgoing.writeHead(response.status, response.headers).end(response.body);
    });
    return new Promise((resolve, reject) => {
      server.once("error", reject);
      server.listen(port, host, () => resolve(server));
    });
  }
}

/** Undefined if the body is too large. */
async function read(incoming: IncomingMessage) {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of incoming) {
    size += chunk.length;
    if (size > maxBodyBytes) return undefined;
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
}

const quoted = (names: string[]) => names.map((name) => JSON.stringify(name)).join(", ");
