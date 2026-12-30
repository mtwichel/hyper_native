/** What every request says about the app and the browser. The browser itself adds `Accept-Language`. */
export function deviceHeaders({ version, build, push }: { version?: string; build?: string; push?: unknown }): Record<string, string> {
  let client = "web";
  for (const [name, value] of Object.entries({ version, build })) {
    const safe = value?.replace(/[^ -~]|["\\]/g, "");
    if (safe) client += `; ${name}="${safe}"`;
  }
  if (push) client += "; push";
  const { timeZone } = Intl.DateTimeFormat().resolvedOptions();
  return { "Hyper-Client": client, ...(timeZone ? { "Hyper-Time-Zone": timeZone } : {}) };
}
