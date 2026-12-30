export interface Request {
  method: string;
  url: URL;
  headers: Record<string, string>;
  body?: string | FormData;
  /** Set when there are files to send. Gets how much has been sent, from 0 to 1. */
  onProgress?: (sent: number) => void;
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
export const fetchTransport: Transport = async (request) => {
  const { method, url, headers, body } = request;
  if (request.onProgress) return sendFiles(request);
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

/** `fetch` can't tell how much it has sent. */
function sendFiles({ method, url, headers, body, onProgress }: Request): Promise<Response> {
  return new Promise((resolve, reject) => {
    const request = new XMLHttpRequest();
    request.open(method, url);
    for (const [name, value] of Object.entries(headers)) request.setRequestHeader(name, value);
    // A large file may take long, but not without any progress.
    let stalled: ReturnType<typeof setTimeout>;
    const wait = () => {
      clearTimeout(stalled);
      stalled = setTimeout(() => request.abort(), 60_000);
    };
    request.upload.onprogress = ({ loaded, total }) => {
      wait();
      onProgress?.(total ? loaded / total : 0);
    };
    request.onloadend = () => clearTimeout(stalled);
    request.onload = () => {
      const lines = request.getAllResponseHeaders().trim().split(/[\r\n]+/).filter(Boolean);
      const received = lines.map((line): [string, string] => [line.slice(0, line.indexOf(":")), line.slice(line.indexOf(":") + 1).trim()]);
      resolve({
        status: request.status, url: new URL(request.responseURL || url), headers: new Headers(received), body: request.responseText,
      });
    };
    request.onerror = request.onabort = () => reject(new UnreachableError(`Could not send to ${url}`));
    wait();
    request.send(body);
  });
}

/** The strings in a header such as `"orders", "bag"`. */
export const quotedList = (header: string | null) =>
  new Set((header ?? "").split(",").map((part) => part.trim().replaceAll('"', "")).filter(Boolean));
