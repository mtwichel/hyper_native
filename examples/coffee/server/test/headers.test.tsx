import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, reply, type ReplyOptions } from "hyper-native";

/** What a route with these options answers. */
async function get(t: TestContext, options: ReplyOptions, sent = {}, markup: any = <screen />) {
  t.mock.method(console, "log", () => {});
  const app = new HyperServer().get("/", () => reply(markup, options)) as HyperServer;
  const server = await app.listen(0);
  try {
    return await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}/`, { headers: sent });
  } finally {
    server.close();
  }
}

test("a reply sets headers, also several of one name", async (t) => {
  const { headers } = await get(t, { headers: { "X-One": "1", Link: ["</a>; rel=next", "</b>; rel=prev"] } });
  assert.equal(headers.get("x-one"), "1");
  assert.equal(headers.get("link"), "</a>; rel=next, </b>; rel=prev");
  assert.match(headers.get("content-type")!, /hyper\+xml/);
});

test("one that the library sets too wins, in any case, but no cookie is lost", async (t) => {
  const { headers } = await get(t, {
    cache: { maxAge: 60 }, cookies: { a: "1" },
    headers: { "cache-control": "no-store", "set-cookie": ["b=2", "c=3"] },
  });
  assert.equal(headers.get("cache-control"), "no-store");
  assert.deepEqual(headers.getSetCookie().map((cookie) => cookie.split(";")[0]), ["a=1", "b=2", "c=3"]);
});

test("a value can't add another header", async (t) => {
  const { headers } = await get(t, { headers: { "X-Name": "Zoë\r\nSet-Cookie: session=stolen", "X-List": ["a\nX-Bad: 1"] } });
  assert.equal(headers.get("x-name"), "Zo%C3%AB%0D%0ASet-Cookie: session=stolen");
  assert.deepEqual([headers.getSetCookie(), headers.get("x-bad")], [[], null]);
});

test("a name that is none is an error", async (t) => {
  const errors = t.mock.method(console, "error", () => {}).mock;
  assert.equal((await get(t, { headers: { "X-A: 1\r\nX-B": "2" } })).status, 500);
  assert.match(String(errors.calls[0].arguments[0]), /Not a header name/);
});

test("they come with a 304, and without markup", async (t) => {
  const options = { cache: { staleIfError: 60 }, headers: { "X-One": "1", ETag: 'W/"v7"' } };
  const unchanged = await get(t, options, { "If-None-Match": 'W/"v7"' });
  assert.deepEqual([unchanged.status, unchanged.headers.get("x-one"), unchanged.headers.get("content-type")], [304, "1", null]);
  const empty = await get(t, { headers: { "X-One": "1" } }, {}, null);
  assert.deepEqual([empty.status, empty.headers.get("x-one")], [204, "1"]);
});
