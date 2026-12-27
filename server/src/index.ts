import { createServer, type IncomingHttpHeaders, type Server } from "node:http";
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

type Handler = (request: Request) => Markup | Reply | Promise<Markup | Reply>;
type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";

export class HyperServer {
  private routes: { method: Method; parts: string[]; handler: Handler }[] = [];

  get = (path: string, handler: Handler) => this.add("GET", path, handler);
  post = (path: string, handler: Handler) => this.add("POST", path, handler);
  put = (path: string, handler: Handler) => this.add("PUT", path, handler);
  patch = (path: string, handler: Handler) => this.add("PATCH", path, handler);
  delete = (path: string, handler: Handler) => this.add("DELETE", path, handler);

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

  listen(port: number, host = "127.0.0.1"): Promise<Server> {
    const server = createServer(async (incoming, outgoing) => {
      let result: Reply;
      try {
        const url = new URL(incoming.url ?? "/", "http://localhost");
        const route = this.match(incoming.method ?? "GET", url.pathname);
        const chunks: Buffer[] = [];
        let size = 0;
        for await (const chunk of incoming) {
          size += chunk.length;
          if (size > maxBodyBytes) break;
          chunks.push(chunk);
        }
        if (size > maxBodyBytes) result = { status: 413 };
        else if (!route) result = { status: 404 };
        else {
          const answer = await route.handler({
            path: url.pathname,
            params: route.params,
            query: url.searchParams,
            form: new URLSearchParams(Buffer.concat(chunks).toString("utf8")),
            headers: incoming.headers,
          });
          result = answer instanceof Markup ? { markup: answer } : answer;
        }
      } catch (error) {
        console.error(error);
        result = { status: 500 };
      }

      const headers: Record<string, string> = { "Cache-Control": "no-cache" };
      if (result.groups) headers["Cache-Groups"] = quoted(result.groups);
      if (result.invalidates) headers["Cache-Group-Invalidation"] = quoted(result.invalidates);
      if (result.close) headers["Nav-Close"] = result.close;
      if (result.tab) headers["Nav-Tab"] = result.tab;
      if (result.open) headers["Nav-Open"] = result.open;
      if (result.markup) headers["Content-Type"] = contentType;
      const status = result.status ?? (result.markup ? 200 : 204);
      console.log(`${incoming.method} ${incoming.url} ${status}`);
      outgoing.writeHead(status, headers).end(result.markup?.xml);
    });
    return new Promise((resolve, reject) => {
      server.once("error", reject);
      server.listen(port, host, () => resolve(server));
    });
  }
}

const quoted = (names: string[]) => names.map((name) => JSON.stringify(name)).join(", ");
