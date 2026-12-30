import type { Middleware } from "./index.ts";

/**
 * Sends a browser that comes back from a sign-in page on to an app, with everything it was given.
 *
 * For a service that returns only to an `https` address, or, like Apple, with a form. `to` is where the
 * app hears of it, such as `com.example.app:/sign-in`, or on the web the callback's own path.
 */
export const returnTo = (path: string, to: string): Middleware => ({ method, url, body }, next) => {
  if (url.pathname !== path) return next();
  const given = method === "POST" ? new URLSearchParams(body) : url.searchParams;
  const headers = { Location: `${to}?${given}`, "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" };
  return { status: 303, headers };
};
