import type { HyperElement } from "./element.ts";

/** One file for a storage service, at an address that the app's own server made for it. */
export interface Upload {
  url: URL;
  headers: Record<string, string>;
  file: File;
  onProgress: (sent: number) => void;
}

/** Sends a file with PUT, and returns the status. It must send no cookies and no token. */
export type Uploader = (upload: Upload) => Promise<number>;

export class UploadError extends Error {}

export const uploadFile: Uploader = async ({ url, headers, file, onProgress }) => {
  // To the page's own origin, only `fetch` can leave out the cookies.
  if (url.origin === location.origin) {
    return (await fetch(url, { method: "PUT", headers, body: file, credentials: "omit", redirect: "error" })).status;
  }
  return (await sendWithProgress("PUT", url, headers, file, onProgress)).status;
};

/** `fetch` can't tell how much it has sent. To another origin, this sends no cookies. */
export function sendWithProgress(
  method: string, url: URL, headers: Record<string, string>, body: File | FormData, onProgress?: (sent: number) => void,
): Promise<XMLHttpRequest> {
  return new Promise((resolve, reject) => {
    const request = new XMLHttpRequest();
    request.open(method, url);
    request.withCredentials = false;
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
    request.onload = () => resolve(request);
    request.onerror = request.onabort = () => reject(new Error(`Could not send to ${url.origin}`));
    wait();
    request.send(body);
  });
}

/** What an `<upload>` asks for. The user's cookies and token are for the app's own server alone. */
export function parseUpload(root: HyperElement, base: URL, file: File): { url: URL; headers: Record<string, string>; reference: string } {
  const url = URL.parse(root.get("url") ?? "", base);
  const reference = root.get("ref");
  const isSafe = url?.protocol === "https:" || (url?.protocol === "http:" && base.protocol === "http:");
  if (!root.get("url") || !url || !isSafe || reference === undefined) throw new UploadError("An <upload> needs a ref, and an https url.");
  const headers: Record<string, string> = {};
  for (const child of root.children) {
    const name = child.tag === "header" ? child.get("name") : undefined;
    if (name && !/^(cookie|authorization)$/i.test(name)) headers[name] = child.get("value") ?? "";
  }
  if (!Object.keys(headers).some((name) => name.toLowerCase() === "content-type")) headers["Content-Type"] = typeOf(file);
  return { url, headers, reference };
}

export const typeOf = (file: File) => file.type || "application/octet-stream";
