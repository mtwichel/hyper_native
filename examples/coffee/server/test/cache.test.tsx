import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { HyperServer, reply } from "hyper-native";

test("a screen that may be kept has an ETag, and is only sent again when it changed", async (t) => {
  let title = "Menu";
  const cache = { maxAge: 60, staleIfError: 600 };
  const app = new HyperServer();
  app.get("/menu", () => reply(<screen title={title} />, { cache, groups: ["menu"] }));
  app.post("/menu", () => reply(<screen title={title} />, { cache }));
  app.get("/gone", () => reply(<screen title="Gone" />, { cache, status: 404 }));
  app.get("/plain", () => <screen title="Plain" />);
  const server = await app.listen(0);
  t.after(() => server.close());
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const get = (path: string, tag = "") => fetch(base + path, { headers: { "If-None-Match": tag } });

  const first = await get("/menu");
  assert.equal(first.headers.get("cache-control"), "private, max-age=60, stale-while-revalidate=0, stale-if-error=600");
  const tag = first.headers.get("etag") ?? "";
  assert.match(tag, /^"[\w-]{22}"$/);

  for (const sent of [tag, `W/${tag}`, `"x", ${tag}`]) {
    const again = await get("/menu", sent);
    assert.equal(again.status, 304);
    assert.equal(await again.text(), "");
    assert.equal(again.headers.get("cache-groups"), '"menu"');
    assert.equal(again.headers.get("etag"), tag);
  }
  title = "New menu";
  const changed = await get("/menu", tag);
  assert.equal(changed.status, 200);
  assert.notEqual(changed.headers.get("etag"), tag);

  for (const response of [await get("/gone"), await get("/plain"), await fetch(`${base}/menu`, { method: "POST" })]) {
    assert.equal(response.headers.get("cache-control"), "no-cache");
    assert.equal(response.headers.get("etag"), null);
  }
});
