/** These run code or read files here, so no setting can allow them. */
const never = ["javascript", "data", "vbscript", "blob", "file"];

/** Which addresses may leave the app. `http` and `https` always, and others when the app lists them. */
export class Schemes {
  private allowed: Set<string>;

  constructor(names: readonly string[] = []) {
    this.allowed = new Set(["http", "https", ...names.map((name) => name.toLowerCase().replace(/[^a-z0-9+.-]/g, ""))]);
  }

  /** The address, or undefined if it may not be opened. */
  resolve(address: string, base: URL): URL | undefined {
    // The browser's own reading of it, which ignores case, tabs and line breaks, is what counts.
    const url = URL.parse(address, base);
    const scheme = url?.protocol.slice(0, -1).toLowerCase() ?? "";
    return url && this.allowed.has(scheme) && !never.includes(scheme) ? url : undefined;
  }
}
