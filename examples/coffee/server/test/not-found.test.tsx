import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, notFound, reply, type NotFound } from "hyper-native";

const screen: NotFound<string> = ({ path, params, user, headers }) =>
  headers["hyper-request"] === "fragment"
    ? reply(undefined, { message: "Gone" })
    : <screen title={`No ${path} ${params.id} for ${user}`} />;

async function start(t: TestContext, own?: NotFound<string>, hasAuth = false) {
  t.mock.method(console, "log", () => {});
  t.mock.method(console, "error", () => {});
  const auth = {
    user: ({ token }: { token?: string }) => {
      if (token === "down") throw new Error("no accounts");
      return token;
    },
    signedOut: () => <app href="/sign-in" />,
  };
  const app = new HyperServer<string>({ notFound: own, ...(hasAuth ? { auth } : {}) });
  app.get("/orders/:id", ({ params }) => (params.id === "7" ? <screen title="Order" /> : notFound()));
  app.public.get("/shared/:id", () => notFound());
  const server = await app.listen(0);
  t.after(() => server.close());
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  return async (path: string, { token, kind = "screen", method = "GET" }: { token?: string; kind?: string; method?: string } = {}) => {
    const headers = { "Hyper-Request": kind, ...(token ? { Authorization: `Bearer ${token}` } : {}) };
    const response = await fetch(base + path, { method, headers });
    return { status: response.status, headers: response.headers, xml: await response.text() };
  };
}

test("an app answers an unknown address, and a route can give the same answer", async (t) => {
  const send = await start(t, screen);
  for (const [path, title] of [["/nope", "No /nope undefined"], ["/orders/8", "No /orders/8 8"]]) {
    const { status, headers, xml } = await send(path);
    assert.deepEqual([status, xml], [404, `<screen title="${title} for undefined"/>`]);
    assert.match(headers.get("content-type")!, /hyper\+xml/);
    const tap = await send(path, { kind: "fragment" });
    assert.deepEqual([tap.status, tap.xml, tap.headers.get("nav-message")], [404, "", "Gone"]);
  }
  assert.equal((await send("/orders/7")).status, 200);
  assert.equal((await send("/orders/7", { method: "POST" })).status, 405);
});

test("its status can be another one, and it can't go around in circles", async (t) => {
  assert.equal((await (await start(t, () => reply(<screen />, { status: 410 })))("/nope")).status, 410);
  assert.deepEqual((({ status, xml }) => [status, xml])(await (await start(t, notFound))("/nope")), [404, ""]);
});

test("someone who is signed out doesn't learn which addresses exist", async (t) => {
  const send = await start(t, screen, true);
  const seen = async (path: string, options = {}) => {
    const { status, headers, xml } = await send(path, options);
    return { status, headers: [...headers].filter(([name]) => name !== "date"), xml };
  };
  const known = await seen("/orders/7");
  assert.deepEqual([known.status, known.xml], [401, '<app href="/sign-in"/>']);
  assert.deepEqual(await seen("/nope"), known);
  assert.deepEqual(await seen("/orders/7", { method: "POST" }), known);
  assert.deepEqual(await seen("/nope", { method: "POST" }), known);
  assert.deepEqual(await seen("/nope", { token: "down" }), await seen("/orders/7", { token: "down" }));

  assert.equal((await send("/nope", { token: "zoe" })).xml, '<screen title="No /nope undefined for zoe"/>');
  assert.equal((await send("/orders/7", { token: "zoe", method: "POST" })).status, 405);
  assert.equal((await send("/shared/1")).xml, '<screen title="No /shared/1 1 for undefined"/>');
});

test("without one, the answer is empty as before", async (t) => {
  for (const hasAuth of [false, true]) {
    const send = await start(t, undefined, hasAuth);
    const { status, headers, xml } = await send("/nope");
    assert.deepEqual([status, xml, headers.get("content-type")], [404, "", null]);
  }
});
