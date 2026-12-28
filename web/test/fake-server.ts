import { UnreachableError, type Request, type Response } from "../src/core/transport.ts";

/** Answers from a table, and remembers what it was asked. */
export class FakeServer {
  private answers = new Map<string, { status: number; headers: Record<string, string>; xml: string }>();
  readonly requests: string[] = [];
  /** The `Authorization` header of each request. */
  readonly tokens: (string | undefined)[] = [];
  /** Whether nothing gets through. */
  isDown = false;
  /** Anything it refuses gets a 401 that leads to signing in. */
  accepts?: (authorization?: string) => boolean;
  /** Each runs once, while the answer to its request is on its way. */
  readonly during = new Map<string, () => Promise<unknown>>();

  on(request: string, xml = "", { status = 200, ...headers }: { status?: number; [header: string]: string | number } = {}) {
    this.answers.set(request, { status, headers: headers as Record<string, string>, xml: xml.trim() });
    return this;
  }

  send = async ({ method, url, body, headers: sent }: Request): Promise<Response> => {
    if (this.isDown) throw new UnreachableError("No connection");
    const key = `${method} ${url.pathname}${url.search}`;
    this.requests.push(body ? `${key} ${body}` : key);
    this.tokens.push(sent.Authorization);
    const isRefused = this.accepts?.(sent.Authorization) === false && key !== "GET /sign-in";
    const { status, headers, xml } = isRefused
      ? { status: 401, headers: {}, xml: '<app href="/sign-in"/>' }
      : (this.answers.get(key) ?? { status: 404, headers: {}, xml: "" });
    const during = this.during.get(key);
    this.during.delete(key);
    await during?.();
    const all = new Headers(headers);
    if (xml && !all.has("content-type")) all.set("content-type", "application/vnd.hyper+xml; charset=utf-8");
    return { status, url: new URL(all.get("x-url") ?? url, url), headers: all, body: xml };
  };
}
