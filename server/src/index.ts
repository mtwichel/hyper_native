import { createHash } from "node:crypto";
import { createServer, type IncomingHttpHeaders, type IncomingMessage, type Server } from "node:http";
import { parseCookies, serializeCookie, type Cookie } from "./cookies.ts";
import { parseDevice, type Device } from "./device.ts";
import { Markup } from "./jsx-runtime.ts";
import { messageHeader, type Message } from "./message.ts";
import { isMultipart, readForm, type UploadedFile } from "./multipart.ts";

export type { UploadedFile } from "./multipart.ts";
export type { Cookie } from "./cookies.ts";
export { parseDevice, type Device } from "./device.ts";
export { Markup, type Child, type Control } from "./jsx-runtime.ts";
export type { Message } from "./message.ts";
export { returnTo } from "./return-to.ts";

const contentType = "application/vnd.hyper+xml; charset=utf-8";

/** Who sent a request, as far as it says so itself. Nothing here has been checked. */
export interface Credentials {
  cookies: Record<string, string>;
  /** From `Authorization: Bearer`. */
  token?: string;
  device: Device;
  headers: IncomingHttpHeaders;
}

export interface Request<User = undefined> extends Credentials {
  /** What `auth.user` returned. In a public route also undefined when it failed. */
  user: User;
  method: string;
  path: string;
  /** Values from the route's `:name` parts. */
  params: Record<string, string>;
  query: URLSearchParams;
  form: URLSearchParams;
  /** What the user chose in each `file-field`. One without a file is not there. */
  files: UploadedFile[];
}

/**
 * How long an app may show its own copy of a screen, in seconds. The last two count from the
 * end of `maxAge`. For most screens: `{ staleWhileRevalidate: 86400, staleIfError: 604800 }`.
 */
export interface CacheTimes {
  /** Show the copy, and send no request. */
  maxAge?: number;
  /** Show the copy at once, and fetch a new one behind it. */
  staleWhileRevalidate?: number;
  /** Show the copy only if the server can't be reached. */
  staleIfError?: number;
}

export interface ReplyOptions {
  status?: number;
  /** For a `get` that loads the shell or a screen. Without it, the app keeps no copy. */
  cache?: CacheTimes;
  /** Cache groups this response belongs to. */
  groups?: string[];
  /** Cache groups that this change makes out of date. */
  invalidates?: string[];
  close?: "screen" | "sheet" | "root";
  tab?: string;
  /**
   * For example `push /orders/7`, or `browser https://example.com/connect` to leave the app.
   * `auth /sign-in/callback https://…` opens a page for signing in, and asks for that path afterwards.
   */
  open?: `${"push" | "sheet" | "cover" | "replace"} /${string}` | `browser ${string}` | `auth /${string} ${string}`;
  /** Shown briefly, whatever the status and wherever the user ends up. */
  message?: Message;
  /** Asks for permission to show notifications, after everything else. */
  ask?: "push";
  /** Cookies to set, by name. Null deletes one. */
  cookies?: Record<string, Cookie | null>;
  /**
   * Any other headers. One that the library sets too, such as `Cache-Control`, replaces that, except
   * `Set-Cookie`, which adds to `cookies`. What a header can't carry, such as a line break, is percent-encoded.
   */
  headers?: Record<string, string | string[]>;
}

export interface Reply extends ReplyOptions {
  markup?: Markup;
  /** Set by `notFound`. */
  isNotFound?: boolean;
}

/** Markup with a status, cache groups or navigation. */
export const reply = (markup: Markup | undefined, options: ReplyOptions = {}): Reply => ({ markup, ...options });

/** What the server's own `notFound` answers, for a route whose order, say, is gone. An empty 404 without one. */
export const notFound = (): Reply => ({ status: 404, isNotFound: true });

/** A request as it arrived, before any route has seen it. */
export interface RawRequest {
  method: string;
  url: URL;
  headers: IncomingHttpHeaders;
  /** Empty for a form with files, which only `bytes` has. */
  body: string;
  bytes: Buffer;
}

/** A response as it will be sent. */
export interface RawResponse {
  status: number;
  headers: Record<string, string | string[]>;
  body?: string | Uint8Array;
}

/** Runs around every request. It can answer by itself, or change what `next` returns. */
export type Middleware = (request: RawRequest, next: () => Promise<RawResponse>) => RawResponse | Promise<RawResponse>;

type Awaitable<T> = T | Promise<T>;
type Handler<User> = (request: Request<User>) => Awaitable<Markup | Reply>;
type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";
interface Route {
  method: Method;
  parts: string[];
  isPublic: boolean;
  handler: Handler<any>;
}

/** Adds routes that need a user, or that don't. */
export class Routes<User> {
  private routes: Route[];
  private isPublic: boolean;

  constructor(routes: Route[], isPublic: boolean) {
    this.routes = routes;
    this.isPublic = isPublic;
  }

  get = (path: string, handler: Handler<User>) => this.add("GET", path, handler);
  post = (path: string, handler: Handler<User>) => this.add("POST", path, handler);
  put = (path: string, handler: Handler<User>) => this.add("PUT", path, handler);
  patch = (path: string, handler: Handler<User>) => this.add("PATCH", path, handler);
  delete = (path: string, handler: Handler<User>) => this.add("DELETE", path, handler);

  private add(method: Method, path: string, handler: Handler<User>) {
    this.routes.push({ method, parts: path.split("/"), isPublic: this.isPublic, handler });
    return this;
  }
}

export interface Auth<User> {
  /**
   * Finds out who sent a request, from its cookies or token. Runs for every route. Return
   * undefined for a missing, expired or forged one. An error here goes to `onError`, except that a
   * public route still runs, with no user.
   */
  user: (credentials: Credentials) => Awaitable<User | undefined>;
  /** The answer for someone who is not signed in, usually `<app href="/sign-in" />`. Its status is 401. */
  signedOut: (credentials: Credentials) => Awaitable<Markup | Reply>;
}

/**
 * Answers a request whose route, or `auth.user`, threw something. The status is 500 unless the
 * answer has one. Undefined gives an empty 500, as without this. The error is logged unless the
 * answer's status is below 500: that is a refusal, such as a 409, and not a failure.
 * `user` is undefined if the error came before it was known.
 */
export type OnError<User> = (error: unknown, request: Request<User | undefined>) => Awaitable<Markup | Reply | undefined>;

/**
 * Answers a request for a path without a route, or whose route returned `notFound()`. The status is 404
 * unless the answer has one. With `auth`, someone who is signed out gets the `signedOut` answer for a path
 * without a route, so `user` is undefined only if a public route returned `notFound()`.
 */
export type NotFound<User> = (request: Request<User | undefined>) => Awaitable<Markup | Reply>;

/** What the log gets for a request, once it is answered. */
export interface LogEntry {
  method: string;
  /** Without the query, which can have secrets, such as the `code` of a sign-in callback. */
  path: string;
  status: number;
  /** Milliseconds, middleware included. */
  took: number;
}

/**
 * With `auth`, every route needs a user, except those added to `public`. That way, a route
 * that someone forgets about is closed.
 */
export class HyperServer<User = undefined> extends Routes<User> {
  /** Routes that anyone may ask for, such as the one to sign in. */
  readonly public: Routes<User | undefined>;
  private middleware: Middleware[] = [];
  private table: Route[];
  private auth?: Auth<User>;
  private onError?: OnError<User>;
  private notFound?: NotFound<User>;
  private log?: (entry: LogEntry) => void;
  private maxBodyBytes: number;

  constructor(options: {
    auth?: Auth<User>;
    onError?: OnError<User>;
    notFound?: NotFound<User>;
    /**
     * Gets every request that reaches the routes, and every one that is refused or fails before that. What a
     * middleware answers by itself is not logged. By default it prints a line, and with `false` nothing does.
     */
    log?: false | ((entry: LogEntry) => void);
    /** A request with more, files included, gets a 413. It is all held in memory. */
    maxBodyBytes?: number;
  } = {}) {
    const table: Route[] = [];
    super(table, false);
    this.table = table;
    this.auth = options.auth;
    this.onError = options.onError;
    this.notFound = options.notFound;
    this.log = options.log === false ? undefined : (options.log ?? (({ method, path, status }) => console.log(`${method} ${path} ${status}`)));
    this.maxBodyBytes = options.maxBodyBytes ?? 1_000_000;
    this.public = new Routes(table, true);
  }

  /** The first one added is the outermost. */
  use(middleware: Middleware) {
    this.middleware.push(middleware);
    return this;
  }

  /** The routes at a path, whatever their method, in the order they were added. */
  private routesAt(path: string) {
    const parts = path.split("/");
    return this.table.filter((route) =>
      route.parts.length === parts.length && route.parts.every((part, i) => part.startsWith(":") || part === parts[i]));
  }

  private async failed(error: unknown, request: Request<User | undefined>): Promise<{ result: Reply; xml?: string }> {
    try {
      const answer = asReply((await this.onError?.(error, request)) ?? {});
      const xml = await answer.markup?.render();
      const status = answer.status ?? 500;
      if (status >= 500) console.error(error);
      return { result: { ...answer, status }, xml };
    } catch (another) {
      console.error(error);
      console.error(another);
      return { result: { status: 500 } };
    }
  }

  /** Runs the route, and turns its answer into HTTP. */
  private async respond({ method: sentMethod, url, headers, bytes }: RawRequest): Promise<RawResponse> {
    // What is sent leaves out the body.
    const method = sentMethod === "HEAD" ? "GET" : sentMethod;
    if (!canDecode(url.pathname)) return { status: 400, headers: {} };
    let sentForm: Awaited<ReturnType<typeof readForm>>;
    try {
      sentForm = await readForm(headers["content-type"], bytes);
    } catch {
      return { status: 400, headers: {} };
    }
    const token = /^Bearer +(\S+) *$/i.exec(headers.authorization ?? "")?.[1];
    const credentials = { cookies: parseCookies(headers.cookie), token, device: parseDevice(headers), headers };
    const { pathname: path, searchParams: query } = url;
    const request: Request<User | undefined> = {
      ...credentials, user: undefined, method, path, params: {}, query, ...sentForm,
    };
    let result: Reply;
    let xml: string | undefined;
    let allow: string | undefined;
    try {
      const routes = this.routesAt(path);
      const route = routes.find((route) => route.method === method);
      if (route) request.params = paramsOf(route, path);
      // Without `notFound`, nobody has to sign in to hear that there is nothing.
      const isPublic = route ? route.isPublic : !this.notFound || routes.some((route) => route.isPublic);
      if (route || !isPublic) {
        try {
          request.user = await this.auth?.user(credentials);
        } catch (error) {
          if (!isPublic) throw error;
          console.error(error);
        }
      }
      if (this.auth && request.user === undefined && !isPublic) {
        result = { status: 401, ...asReply(await this.auth.signedOut(credentials)) };
      } else if (route) {
        result = asReply(await route.handler(request));
      } else if (routes.length) {
        result = { status: 405 };
        allow = [...new Set(routes.flatMap((route) => (route.method === "GET" ? ["GET", "HEAD"] : route.method)))].join(", ");
      } else {
        result = notFound();
      }
      if (result.isNotFound && this.notFound) result = { status: 404, ...asReply(await this.notFound(request)) };
      xml = await result.markup?.render();
    } catch (error) {
      ({ result, xml } = await this.failed(error, request));
    }

    const status = result.status ?? (result.markup ? 200 : 204);
    const sent: RawResponse["headers"] = { "Cache-Control": "no-cache" };
    if (allow) sent.Allow = allow;
    let isUnchanged = false;
    if (result.cache && method === "GET" && status === 200 && xml !== undefined) {
      const { maxAge = 0, staleWhileRevalidate = 0, staleIfError = 0 } = result.cache;
      sent["Cache-Control"] = `private, max-age=${maxAge}, stale-while-revalidate=${staleWhileRevalidate}, stale-if-error=${staleIfError}`;
      const tag = ownTag(result) ?? `"${createHash("sha256").update(xml).digest("base64url").slice(0, 22)}"`;
      sent.ETag = tag;
      isUnchanged = (headers["if-none-match"] ?? "").split(",").some((each) => each.trim().replace(/^W\//, "") === tag.replace(/^W\//, ""));
    }
    if (result.groups) sent["Cache-Groups"] = quoted(result.groups);
    if (result.invalidates) sent["Cache-Group-Invalidation"] = quoted(result.invalidates);
    if (result.close) sent["Nav-Close"] = result.close;
    if (result.tab) sent["Nav-Tab"] = result.tab;
    if (result.open) sent["Nav-Open"] = headerSafe(result.open);
    if (result.message) sent["Nav-Message"] = messageHeader(result.message);
    if (result.ask) sent["Hyper-Ask"] = result.ask;
    // A proxy, as every host has, says what the app used to reach it.
    const isSecure = headers["x-forwarded-proto"]?.toString().split(",")[0].trim() === "https";
    const cookies = Object.entries(result.cookies ?? {});
    if (cookies.length) sent["Set-Cookie"] = cookies.map(([name, cookie]) => serializeCookie(name, cookie, isSecure));
    if (result.markup && !isUnchanged) sent["Content-Type"] = contentType;
    // HTTP asks for this with a 401.
    if (status === 401) sent["WWW-Authenticate"] = "Bearer";
    addHeaders(sent, result.headers);
    if (isUnchanged) return { status: 304, headers: sent };
    return { status, headers: sent, body: xml };
  }

  /** A log that fails must not take the answer with it. */
  private write(entry: LogEntry) {
    (async () => this.log?.(entry))().catch((error) => console.error(error));
  }

  listen(port: number, host = "127.0.0.1"): Promise<Server> {
    const server = createServer(async (incoming, outgoing) => {
      const start = performance.now();
      const method = incoming.method ?? "GET";
      const url = new URL(addressOf(incoming.url));
      let response: RawResponse;
      let isLogged = true;
      try {
        const bytes = await read(incoming, this.maxBodyBytes);
        if (bytes === undefined) response = { status: 413, headers: {} };
        else {
          const body = isMultipart(incoming.headers["content-type"]) ? "" : bytes.toString("utf8");
          const request = { method, url, headers: incoming.headers, body, bytes };
          isLogged = false;
          const run = this.middleware.reduceRight<() => Promise<RawResponse>>(
            (next, middleware) => async () => middleware(request, next),
            () => {
              isLogged = true;
              return this.respond(request);
            },
          );
          response = await run();
        }
      } catch (error) {
        console.error(error);
        isLogged = true;
        response = { status: 500, headers: {} };
      }
      if (isLogged) this.write({ method, path: url.pathname, status: response.status, took: performance.now() - start });
      const { status, headers, body } = response;
      // Said here, so that a HEAD has it too. Node leaves out the body of that.
      const length = body === undefined ? {} : { "Content-Length": Buffer.byteLength(body) };
      outgoing.writeHead(status, { ...headers, ...length }).end(body);
    });
    return new Promise((resolve, reject) => {
      server.once("error", reject);
      server.listen(port, host, () => resolve(server));
    });
  }
}

/** Undefined if the body is too large. */
async function read(incoming: IncomingMessage, limit: number) {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of incoming) {
    size += chunk.length;
    // The rest is read too, since most clients look for an answer only after they have sent everything.
    if (size <= limit) chunks.push(chunk);
    else chunks.length = 0;
  }
  return size > limit ? undefined : Buffer.concat(chunks);
}

/** The path, also if it begins with two slashes, or if a proxy sends the whole address. */
function addressOf(target = "/") {
  const path = target.replace(/^https?:\/\/[^/?#]*/i, "");
  return `http://localhost${path.startsWith("/") ? "" : "/"}${path}`;
}

function canDecode(path: string) {
  try {
    decodeURIComponent(path);
    return true;
  } catch {
    return false;
  }
}

function paramsOf({ parts }: Route, path: string) {
  const values = path.split("/");
  return Object.fromEntries(parts.flatMap((part, i) => (part.startsWith(":") ? [[part.slice(1), decodeURIComponent(values[i])]] : [])));
}

const asReply = (answer: Markup | Reply): Reply => (answer instanceof Markup ? { markup: answer } : answer);

/** Encodes what a header can't carry, as a browser does with an address. */
const headerSafe = (text: string) => text.replace(/[^\x20-\x7e]+/g, (part) => encodeURIComponent(Buffer.from(part).toString()));

const ownTag = ({ headers = {} }: Reply) => Object.entries(headers).find(([name]) => name.toLowerCase() === "etag")?.[1].toString();

/** Those of a reply win, except that no cookie is lost. */
function addHeaders(sent: RawResponse["headers"], own: ReplyOptions["headers"] = {}) {
  for (const [name, value] of Object.entries(own)) {
    if (!/^[\w!#$%&'*+.^`|~-]+$/.test(name)) throw new Error(`Not a header name: ${name}`);
    const old = Object.keys(sent).find((each) => each.toLowerCase() === name.toLowerCase()) ?? name;
    const values = [value].flat().map(headerSafe);
    sent[old] = old.toLowerCase() === "set-cookie" ? [sent[old] ?? [], values].flat() : Array.isArray(value) ? values : values[0];
  }
}

const quoted = (names: string[]) => names.map((name) => JSON.stringify(name)).join(", ");
