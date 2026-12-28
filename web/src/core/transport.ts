export interface Request {
  method: string;
  url: URL;
  headers: Record<string, string>;
  body?: string;
}

/** `url` is the last one, after any redirects. */
export interface Response {
  status: number;
  url: URL;
  headers: Headers;
  body: string;
}

/** How requests reach the server. Throws an `UnreachableError` when there was no answer at all. */
export type Transport = (request: Request) => Promise<Response>;

export class UnreachableError extends Error {}

/** The browser keeps the cookies and follows redirects by itself. */
export const fetchTransport: Transport = async ({ method, url, headers, body }) => {
  try {
    const response = await fetch(url, {
      method,
      headers,
      body,
      // The page and a screen can have one address. The browser must never show one for the other.
      cache: "no-store",
      signal: AbortSignal.timeout(20_000),
    });
    return { status: response.status, url: new URL(response.url || url), headers: response.headers, body: await response.text() };
  } catch (error) {
    throw new UnreachableError(String(error), { cause: error });
  }
};

/** The strings in a header such as `"orders", "bag"`. */
export const quotedList = (header: string | null) =>
  new Set((header ?? "").split(",").map((part) => part.trim().replaceAll('"', "")).filter(Boolean));
