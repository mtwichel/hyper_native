/** A cookie's value, or that with how long and where it counts. */
export type Cookie =
  | string
  | {
      value: string;
      /** In seconds. Without it, the cookie is gone when the app's process ends. */
      maxAge?: number;
      /** Only over https. By default, when the request came over https. */
      secure?: boolean;
      path?: string;
      domain?: string;
      sameSite?: "Strict" | "Lax" | "None";
    };

export function parseCookies(header = ""): Record<string, string> {
  // Without a prototype, so that a cookie can have any name.
  const cookies: Record<string, string> = Object.create(null);
  for (const part of header.split(";")) {
    const equals = part.indexOf("=");
    if (equals < 0) continue;
    const name = part.slice(0, equals).trim();
    // The most specific one comes first.
    if (!name || name in cookies) continue;
    const value = part.slice(equals + 1).trim();
    try {
      cookies[name] = decodeURIComponent(value);
    } catch {
      cookies[name] = value;
    }
  }
  return cookies;
}

/** Null gives a cookie that deletes the earlier one. */
export function serializeCookie(name: string, cookie: Cookie | null, isSecure: boolean): string {
  const { value, maxAge, secure = isSecure, path = "/", domain, sameSite = "Lax" } =
    cookie === null ? { value: "", maxAge: 0 } : typeof cookie === "string" ? { value: cookie } : cookie;
  if (!/^[\w!#$%&'*+.^`|~-]+$/.test(name)) throw new Error(`Not a cookie name: ${name}`);
  if (/[;\s]/.test(path + (domain ?? ""))) throw new Error(`Not a path and domain for a cookie: ${path} ${domain}`);
  const parts = [`${name}=${encodeURIComponent(value)}`, `Path=${path}`, "HttpOnly", `SameSite=${sameSite}`];
  if (maxAge !== undefined) parts.push(`Max-Age=${Math.floor(maxAge)}`);
  if (domain) parts.push(`Domain=${domain}`);
  if (secure) parts.push("Secure");
  return parts.join("; ");
}
