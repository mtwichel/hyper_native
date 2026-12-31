import { createHash } from "node:crypto";
import { createServer, type IncomingHttpHeaders, type IncomingMessage, type Server } from "node:http";
import { parseCookies, serializeCookie, type Cookie } from "./cookies.ts";
import { parseDevice, type Device } from "./device.ts";
import { Markup } from "./jsx-runtime.ts";
import { parseLocation, type SentLocation } from "./location.ts";
import { messageHeader, type Message } from "./message.ts";
import { isMultipart, readForm, type UploadedFile } from "./multipart.ts";

export type { UploadedFile } from "./multipart.ts";
export type { Cookie } from "./cookies.ts";
export { parseDevice, type Device } from "./device.ts";
export type { SentLocation } from "./location.ts";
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
  private maxBodyBytes: number;

  /** A request with more than `maxBodyBytes`, files included, gets a 413. It is all held in memory. */
  constructor(options: { auth?: Auth<User>; onError?: OnError<User>; maxBodyBytes?: number } = {}) {
    const table: Route[] = [];
    super(table, false);
    this.table = table;
    this.auth = options.auth;
    this.onError = options.onError;
    this.maxBodyBytes = options.maxBodyBytes ?? 1_000_000;
    this.public = new Routes(table, true);
  }

  /** The first one added is the outermost. */
  use(middleware: Middleware) {
    this.middleware.push(middleware);
    return this;
  }

  /** The first route that matches, in the order they were added. */
  private match(method: string, path: string) {
    const parts = path.split("/");
    for (const route of this.table) {
      if (route.method !== method || route.parts.length !== parts.length) continue;
      const params: Record<string, string> = {};
      const matches = route.parts.every((part, i) => {
        if (!part.startsWith(":")) return part === parts[i];
        params[part.slice(1)] = decodeURIComponent(parts[i]);
        return true;
      });
      if (matches) return { route, params };
    }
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
  private async respond({ method, url, headers, bytes }: RawRequest): Promise<RawResponse> {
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
      location: parseLocation(headers),
      reminder: (["granted", "denied", "unavailable"] as const).find((each) => each === headers["hyper-reminder"]),
    };
    let result: Reply;
    let xml: string | undefined;
    try {
      const match = this.match(method, path);
      if (!match) result = { status: 404 };
      else {
        const { route, params } = match;
        request.params = params;
        try {
          request.user = await this.auth?.user(credentials);
        } catch (error) {
          if (!route.isPublic) throw error;
          console.error(error);
        }
        if (this.auth && request.user === undefined && !route.isPublic) {
          result = { status: 401, ...asReply(await this.auth.signedOut(credentials)) };
        } else {
          result = asReply(await route.handler(request));
        }
      }
      xml = await result.markup?.render();
    } catch (error) {
      ({ result, xml } = await this.failed(error, request));
    }

    const status = result.status ?? (result.markup ? 200 : 204);
    const sent: RawResponse["headers"] = { "Cache-Control": "no-cache" };
    let isUnchanged = false;
    if (result.cache && method === "GET" && status === 200 && xml !== undefined) {
      const { maxAge = 0, staleWhileRevalidate = 0, staleIfError = 0 } = result.cache;
      sent["Cache-Control"] = `private, max-age=${maxAge}, stale-while-revalidate=${staleWhileRevalidate}, stale-if-error=${staleIfError}`;
      const tag = `"${createHash("sha256").update(xml).digest("base64url").slice(0, 22)}"`;
      sent.ETag = tag;
      isUnchanged = (headers["if-none-match"] ?? "").split(",").some((each) => each.trim().replace(/^W\//, "") === tag);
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
    // A proxy, as every host has, says what the app used to reach it.
    const isSecure = headers["x-forwarded-proto"]?.toString().split(",")[0].trim() === "https";
    const cookies = Object.entries(result.cookies ?? {});
    if (cookies.length) sent["Set-Cookie"] = cookies.map(([name, cookie]) => serializeCookie(name, cookie, isSecure));
    if (isUnchanged) {
      console.log(`${method} ${url.pathname}${url.search} 304`);
      return { status: 304, headers: sent };
    }
    if (result.markup) sent["Content-Type"] = contentType;
    // HTTP asks for this with a 401.
    if (status === 401) sent["WWW-Authenticate"] = "Bearer";
    console.log(`${method} ${url.pathname}${url.search} ${status}`);
    return { status, headers: sent, body: xml };
  }

  listen(port: number, host = "127.0.0.1"): Promise<Server> {
    const server = createServer(async (incoming, outgoing) => {
      let response: RawResponse;
      try {
        const bytes = await read(incoming, this.maxBodyBytes);
        if (bytes === undefined) response = { status: 413, headers: {} };
        else {
          const url = new URL(incoming.url ?? "/", "http://localhost");
          const body = isMultipart(incoming.headers["content-type"]) ? "" : bytes.toString("utf8");
          const request = { method: incoming.method ?? "GET", url, headers: incoming.headers, body, bytes };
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

const asReply = (answer: Markup | Reply): Reply => (answer instanceof Markup ? { markup: answer } : answer);

/** Encodes what a header can't carry, as a browser does with an address. */
const headerSafe = (text: string) => text.replace(/[^\x20-\x7e]+/g, (part) => encodeURIComponent(Buffer.from(part).toString()));

const quoted = (names: string[]) => names.map((name) => JSON.stringify(name)).join(", ");
