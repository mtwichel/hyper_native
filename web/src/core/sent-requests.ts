import type { Transport } from "./transport.ts";

/** What the controls in a `preview` would have sent, in order. */
export class SentRequests {
  /** Such as `GET /menu?page=2` and `POST /bag size=large&milk=oat`. A form with files has only its address. */
  readonly requests: string[] = [];

  /** Answers every request with nothing, which changes nothing. */
  readonly transport: Transport = async ({ method, url, body }) => {
    this.requests.push(`${method} ${url.pathname}${url.search}${typeof body === "string" && body ? ` ${body}` : ""}`);
    return { status: 204, url, headers: new Headers(), body: "" };
  };
}
