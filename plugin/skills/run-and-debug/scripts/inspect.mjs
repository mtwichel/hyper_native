#!/usr/bin/env node
// Prints what the server's inspector has recorded.
// node inspect.mjs [--last 20] [--path /bag] [--id 12] [--url http://127.0.0.1:4100]
import { parseArgs } from "node:util";

const { values } = parseArgs({
  options: {
    url: { type: "string", default: "http://127.0.0.1:4100" },
    last: { type: "string", default: "20" }, path: { type: "string" }, id: { type: "string" },
  },
});

let exchanges;
try {
  // The server listens on IPv4, and older versions of Node try only IPv6 for "localhost".
  const response = await fetch(new URL("/_inspect/exchanges", values.url.replace("//localhost", "//127.0.0.1")));
  if (!response.ok) throw new Error(`it answered ${response.status}`);
  ({ exchanges } = await response.json());
} catch (error) {
  console.error(`No inspector at ${values.url} (${error.cause?.code ?? error.message}). Is \`npm run dev\` running there?`);
  process.exit(1);
}

const lines = (object) => Object.entries(object).map(([name, value]) => `  ${name}: ${value}`).join("\n");

if (values.id) {
  const found = exchanges.find((exchange) => exchange.id === Number(values.id));
  if (!found) {
    console.error(`No request ${values.id}. It may be from before the server restarted.`);
    process.exit(1);
  }
  const { method, path, request, response } = found;
  console.log(`${method} ${path}\n${lines(request.headers)}`);
  if (request.body) console.log(`\nForm\n${[...new URLSearchParams(request.body)].map(([name, value]) => `  ${name} = ${value}`).join("\n")}`);
  // A new line before each tag is enough to read it, and keeps the text as it was sent.
  console.log(`\nStatus ${response.status}\n${lines(response.headers)}\n${(response.body ?? "").replace(/></g, ">\n<")}`);
} else {
  const shown = exchanges.filter((exchange) => !values.path || exchange.path.startsWith(values.path)).slice(-Number(values.last));
  if (!shown.length) console.log("No requests yet. Open an app.");
  for (const { id, at, method, path, request, response } of shown) {
    const extra = Object.entries(response.headers)
      .filter(([name]) => /^(nav-|cache-group)/i.test(name))
      .map(([name, value]) => `${name}: ${value}`);
    const from = [request.headers["hyper-platform"], request.headers["hyper-request"]].filter(Boolean).join(" ");
    console.log([String(id).padStart(4), new Date(at).toLocaleTimeString(), method.padEnd(6), response.status, path, from && `(${from})`, ...extra].filter(Boolean).join("  "));
  }
}
