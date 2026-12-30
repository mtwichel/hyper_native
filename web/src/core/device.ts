/** What every request says about the app and the browser. The browser itself adds `Accept-Language`. */
export function deviceHeaders({ version, build }: { version?: string; build?: string }): Record<string, string> {
  let client = "web";
  for (const [name, value] of Object.entries({ version, build })) {
    const safe = value?.replace(/[^ -~]|["\\]/g, "");
    if (safe) client += `; ${name}="${safe}"`;
  }
  const { timeZone } = Intl.DateTimeFormat().resolvedOptions();
  return { "Hyper-Client": client, ...(timeZone ? { "Hyper-Time-Zone": timeZone } : {}) };
}
