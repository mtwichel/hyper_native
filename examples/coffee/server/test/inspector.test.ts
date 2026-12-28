import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { inspector } from "hyper-native/inspector";
import { coffeeApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

async function start(app: ReturnType<typeof coffeeApp>, run: (base: string) => Promise<void>) {
  const server = await app.listen(0);
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}`);
  } finally {
    server.close();
  }
}

test("the inspector keeps what was sent both ways, but not its own requests", () =>
  start(coffeeApp(new Store()).use(inspector({ limit: 2 })), async (base) => {
    const read = async (query = "") => (await fetch(`${base}/_inspect/exchanges${query}`)).json();
    await fetch(`${base}/orders`);
    await fetch(`${base}/menu`, { headers: { "Hyper-Request": "screen" } });
    await fetch(`${base}/bag?drink=latte`, { method: "POST", body: new URLSearchParams({ name: " " }) });
    assert.match(await (await fetch(`${base}/_inspect`)).text(), /<title>Hyper inspector/);

    const { run, exchanges } = await read();
    assert.deepEqual(exchanges.map((each: any) => `${each.method} ${each.path} ${each.response.status}`), [
      "GET /menu 200", "POST /bag?drink=latte 422",
    ]);
    assert.equal(exchanges[0].request.headers["hyper-request"], "screen");
    assert.equal(exchanges[0].response.headers["Cache-Groups"], '"menu", "bag-count"');
    assert.equal(exchanges[1].request.body, "name=+");
    assert.match(exchanges[1].response.body, /We need a name/);
    assert.equal((await read(`?run=${run}&after=2`)).exchanges.length, 1);
    assert.equal((await read(`?run=old&after=2`)).exchanges.length, 2);
  }));

test("middleware runs outermost first, and can answer by itself", () => {
  const seen: string[] = [];
  const app = coffeeApp(new Store())
    .use(async (_, next) => {
      seen.push("in");
      const response = await next();
      seen.push("out");
      return { ...response, headers: { ...response.headers, "X-Test": "yes" } };
    })
    .use(({ url }, next) => {
      seen.push(url.pathname);
      return url.pathname === "/closed" ? { status: 503, headers: {} } : next();
    });
  return start(app, async (base) => {
    assert.equal((await fetch(`${base}/closed`)).status, 503);
    const menu = await fetch(`${base}/menu`);
    assert.deepEqual([menu.status, menu.headers.get("x-test")], [200, "yes"]);
    assert.deepEqual(seen, ["in", "/closed", "out", "in", "/menu", "out"]);
  });
});

test("nothing is inspected unless asked", () =>
  start(coffeeApp(new Store()), async (base) => {
    assert.equal((await fetch(`${base}/_inspect`)).status, 404);
  }));
