import { Buffer } from "node:buffer";
import { createHash } from "node:crypto";
import type { IncomingHttpHeaders, Server } from "node:http";
import { parseCookies, serializeCookie, type Cookie } from "./cookies.ts";
import { parseDevice, type Device } from "./device.ts";
import { Markup } from "./jsx-runtime.ts";
import { parseLocation, type SentLocation } from "./location.ts";
import { messageHeader, type Message } from "./message.ts";
import { isMultipart, readForm, type UploadedFile } from "./multipart.ts";
import { Values } from "./values.ts";

export type { UploadedFile } from "./multipart.ts";
export type { Cookie } from "./cookies.ts";
export { parseDevice, type Device } from "./device.ts";
export type { SentLocation } from "./location.ts";
export { Markup, type Child, type Control } from "./jsx-runtime.ts";
export type { Message } from "./message.ts";
export { returnTo } from "./return-to.ts";
export { ValueKey, Values } from "./values.ts";

const contentType = "application/vnd.hyper+xml; charset=utf-8";

/** Who sent a request, as far as it says so itself. Nothing here has been checked. */
export interface Credentials {
  cookies: Record<string, string>;
  /** From `Authorization: Bearer`. */
  token?: string;
  device: Device;
  headers: IncomingHttpHeaders;
  /** What middleware has added. Unlike all the rest, none of it comes from the client. */
  values: Values;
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
  /** Where the user is, or why not, if the control had `ask="location"`. Never put it in an address or a log. */
  location?: SentLocation;
  /**
   * Whether the device may show the reminder of a control with `remind`. `unavailable` also if its time has passed.
   * Undefined if the control has none, or the app is from before it could.
   */
  reminder?: "granted" | "denied" | "unavailable";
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
  /** What a device that can does to the user's hand. It must never be the only sign of something. */
  haptic?: "success" | "warning" | "error";
  /** The name of a sound that is built into the app. The same goes for it. An app without it plays nothing. */
  sound?: string;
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
  cookies: Record<string, string>;
  /** What to hand to later middleware, `auth` and the route. */
  values: Values;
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

/**
 * An answer with more cookies, for middleware. One that the answer sets already stays as it is, so a
 * route has the last word.
 */
export function withCookies(response: RawResponse, request: RawRequest, cookies: Record<string, Cookie | null>): RawResponse {
  const name = Object.keys(response.headers).find((each) => each.toLowerCase() === "set-cookie") ?? "Set-Cookie";
  const old = [response.headers[name] ?? []].flat();
  const added = Object.entries(cookies).filter(([name]) => !old.some((each) => each.startsWith(`${name}=`)));
  return { ...response, headers: { ...response.headers, [name]: [...old, ...serialize(Object.fromEntries(added), request)] } };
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
 * Answers a request whose route, middleware or `auth.user` threw something. The status is 500 unless the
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

  private async failed(error: unknown, request: Request<User | undefined>): Promise<Answer> {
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

  /** Runs the route. */
  private async route(request: Request<User | undefined>): Promise<Answer> {
    const { method, path } = request;
    try {
      let result: Reply;
      const routes = this.routesAt(path);
      const route = routes.find((route) => route.method === method);
      if (route) request.params = paramsOf(route, path);
      // Without `notFound`, nobody has to sign in to hear that there is nothing.
      const isPublic = route ? route.isPublic : !this.notFound || routes.some((route) => route.isPublic);
      if (route || !isPublic) {
        try {
          request.user = await this.auth?.user(request);
        } catch (error) {
          if (!isPublic) throw error;
          console.error(error);
        }
      }
      if (this.auth && request.user === undefined && !isPublic) {
        result = { status: 401, ...asReply(await this.auth.signedOut(request)) };
      } else if (route) {
        result = asReply(await route.handler(request));
      } else if (routes.length) {
        result = { status: 405, headers: { Allow: methodsOf(routes) } };
      } else {
        result = notFound();
      }
      if (result.isNotFound && this.notFound) result = { status: 404, ...asReply(await this.notFound(request)) };
      return { result, xml: await result.markup?.render() };
    } catch (error) {
      return this.failed(error, request);
    }
  }

  /** Runs the middleware, and in the middle of it the route. */
  private async respond(raw: RawRequest): Promise<{ response: Response; isRouted: boolean }> {
    let request: Request<User | undefined> | undefined;
    let isRouted = false;
    const inner = async (): Promise<RawResponse> => {
      isRouted = true;
      if (!canDecode(raw.url.pathname)) return { status: 400, headers: {} };
      try {
        request = await requestFrom(raw);
      } catch {
        return { status: 400, headers: {} };
      }
      return toHttp(await this.route(request), request, raw);
    };
    try {
      const run = this.middleware.reduceRight<() => Promise<RawResponse>>(
        (next, middleware) => async () => middleware(raw, next), inner);
      return { response: toResponse(await run(), raw), isRouted };
    } catch (error) {
      // Its form may be what is wrong.
      request ??= await requestFrom(raw).catch(() => requestFrom({ ...raw, bytes: Buffer.alloc(0), headers: { ...raw.headers, "content-type": undefined } }));
      try {
        return { response: toResponse(toHttp(await this.failed(error, request), request, raw), raw), isRouted: true };
      } catch (another) {
        console.error(another);
        return { response: new Response(null, { status: 500 }), isRouted: true };
      }
    }
  }

  /**
   * Answers a standard `Request`, with no port. So this server can be a part of another one, or run where
   * there is no port to listen on. It can be passed on by itself, as in `{ fetch: app.fetch }`.
   *
   * The library needs `node:buffer` and `node:crypto` for this. `listen`, `web` and `inspector` need all of Node.
   */
  fetch = async (request: globalThis.Request): Promise<Response> => {
    const start = performance.now();
    const { method } = request;
    const url = new URL(request.url);
    const headers: IncomingHttpHeaders = Object.fromEntries(request.headers);
    let response: Response;
    let isLogged = true;
    const bytes = await read(request.body, this.maxBodyBytes);
    if (typeof bytes === "number") response = new Response(null, { status: bytes });
    else {
      const body = isMultipart(headers["content-type"]) ? "" : bytes.toString("utf8");
      ({ response, isRouted: isLogged } = await this.respond({
        method, url, headers, cookies: parseCookies(headers.cookie), values: new Values(), body, bytes,
      }));
    }
    if (isLogged) this.write({ method, path: url.pathname, status: response.status, took: performance.now() - start });
    return response;
  };

  /** A log that fails must not take the answer with it. */
  private write(entry: LogEntry) {
    (async () => this.log?.(entry))().catch((error) => console.error(error));
  }

  /** Answers over HTTP at a port, in Node. */
  async listen(port: number, host = "127.0.0.1"): Promise<Server> {
    // Only here, since not every place with a `fetch` has this.
    const { listen } = await import("./listen.ts");
    return listen(this.fetch, port, host, (method, path) => {
      this.write({ method, path, status: 501, took: 0 });
      return new Response(null, { status: 501 });
    });
  }
}

/** What a route, `notFound` or `onError` answered, and its markup. */
interface Answer {
  result: Reply;
  xml?: string;
}

/** Throws if a multipart body is damaged. */
async function requestFrom({ method, url, headers, cookies, values, bytes }: RawRequest): Promise<Request<undefined>> {
  const token = /^Bearer +(\S+) *$/i.exec(headers.authorization ?? "")?.[1];
  return {
    cookies, token, device: parseDevice(headers), headers, values, user: undefined,
    location: parseLocation(headers),
    reminder: (["granted", "denied", "unavailable"] as const).find((each) => each === headers["hyper-reminder"]),
    // The body of the answer is left out later.
    method: method === "HEAD" ? "GET" : method,
    path: url.pathname, params: {}, query: url.searchParams, ...(await readForm(headers["content-type"], bytes)),
  };
}

/** Turns an answer into HTTP. */
function toHttp({ result, xml }: Answer, { method, headers }: Request<unknown>, raw: RawRequest): RawResponse {
  const status = result.status ?? (result.markup ? 200 : 204);
  const sent: RawResponse["headers"] = { "Cache-Control": "no-cache" };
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
  if (result.haptic) sent["Hyper-Haptic"] = result.haptic;
  if (result.sound) sent["Hyper-Sound"] = headerSafe(result.sound);
  if (result.ask) sent["Hyper-Ask"] = result.ask;
  const cookies = serialize(result.cookies ?? {}, raw);
  if (cookies.length) sent["Set-Cookie"] = cookies;
  if (result.markup && !isUnchanged) sent["Content-Type"] = contentType;
  // HTTP asks for this with a 401.
  if (status === 401) sent["WWW-Authenticate"] = "Bearer";
  addHeaders(sent, result.headers);
  return isUnchanged ? { status: 304, headers: sent } : { status, headers: sent, body: xml };
}

function serialize(cookies: Record<string, Cookie | null>, { headers, url }: RawRequest) {
  // A proxy, as every host has, says what the app used to reach it.
  const scheme = headers["x-forwarded-proto"]?.toString().split(",")[0].trim() ?? url.protocol.slice(0, -1);
  return Object.entries(cookies).map(([name, cookie]) => serializeCookie(name, cookie, scheme === "https"));
}

function toResponse({ status, headers, body }: RawResponse, { method }: RawRequest): Response {
  const sent = new Headers();
  for (const [name, value] of Object.entries(headers)) for (const each of [value].flat()) sent.append(name, each);
  // These never have a body.
  if (body === undefined || [204, 205, 304].includes(status)) return new Response(null, { status, headers: sent });
  // Said here, so that a HEAD has it too.
  sent.set("Content-Length", String(Buffer.byteLength(body)));
  return new Response(method === "HEAD" ? null : (body as BodyInit), { status, headers: sent });
}

/** The status if there is no use in going on: the body is too large, or did not arrive whole. */
async function read(body: ReadableStream<Uint8Array> | null, limit: number): Promise<Buffer | 413 | 400> {
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for await (const chunk of body ?? []) {
      size += chunk.length;
      // The rest is read too, since most clients look for an answer only after they have sent everything.
      if (size <= limit) chunks.push(chunk);
      else chunks.length = 0;
    }
  } catch {
    return 400;
  }
  return size > limit ? 413 : Buffer.concat(chunks);
}

function canDecode(path: string) {
  try {
    decodeURIComponent(path);
    return true;
  } catch {
    return false;
  }
}

const methodsOf = (routes: Route[]) =>
  [...new Set(routes.flatMap(({ method }) => (method === "GET" ? ["GET", "HEAD"] : method)))].join(", ");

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
