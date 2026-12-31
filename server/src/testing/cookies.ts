interface Kept {
  name: string;
  value: string;
  path: string;
  isSecure: boolean;
  expires: number;
}

/** Keeps cookies as a browser does. */
export class CookieJar {
  private kept: Kept[] = [];

  store(headers: string[], url: URL) {
    for (const header of headers) {
      const [pair, ...rest] = header.split(";").map((part) => part.trim());
      const equals = pair.indexOf("=");
      const attributes = new Map(rest.map((part) => {
        const [name, ...value] = part.split("=");
        return [name.toLowerCase(), value.join("=")] as const;
      }));
      const domain = attributes.get("domain")?.replace(/^\./, "").toLowerCase();
      const isSecure = attributes.has("secure");
      // As in a browser, which is what makes a sign-in screen come back.
      if ((domain && url.hostname !== domain && !url.hostname.endsWith(`.${domain}`)) || (isSecure && url.protocol !== "https:")) continue;
      const [maxAge, date] = [attributes.get("max-age"), attributes.get("expires")];
      const cookie = {
        name: pair.slice(0, equals), value: pair.slice(equals + 1), path: attributes.get("path") || "/", isSecure,
        expires: maxAge ? Date.now() + Number(maxAge) * 1000 : date ? Date.parse(date) : Infinity,
      };
      this.kept = [...this.kept.filter(({ name, path }) => name !== cookie.name || path !== cookie.path), cookie];
    }
  }

  /** Those for an address, the most specific path first. */
  for(url: URL): [name: string, value: string][] {
    this.kept = this.kept.filter(({ expires }) => expires > Date.now());
    return this.kept
      .filter(({ path, isSecure }) =>
        (url.pathname === path || url.pathname.startsWith(path.replace(/\/?$/, "/"))) && (!isSecure || url.protocol === "https:"))
      .sort((a, b) => b.path.length - a.path.length)
      .map(({ name, value }) => [name, value]);
  }
}
