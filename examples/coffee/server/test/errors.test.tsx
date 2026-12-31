import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { type TestContext, test } from "node:test";
import { HyperServer, reply, type OnError } from "hyper-native";

/** An app where the token "down" makes `auth.user` throw, and what it logged. */
async function start(t: TestContext, onError?: OnError<string>) {
  const logged = t.mock.method(console, "error", () => {}).mock;
  const app = new HyperServer<string>({
    auth: {
      user: ({ token }) => {
        if (token === "down") throw new Error("no accounts");
        return token;
      },
      signedOut: () => <app href="/sign-in" />,
    },
    onError,
  });
  app.get("/me", ({ user }) => <screen title={user} />);
  app.get("/trips/:id", async () => { throw new Error("no trips"); });
  app.post("/trips", () => { throw new Error("no saving"); });
  app.public.get("/sign-in", ({ user }) => <screen title={user ?? "Sign in"} />);
  app.public.get("/broken", () => { throw new Error("broken"); });
  const server = await app.listen(0);
  t.after(() => server.close());
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const send = async (path: string, token = "zoe", method = "GET") => {
    const response = await fetch(base + path, { method, headers: { Authorization: `Bearer ${token}` } });
    return { status: response.status, headers: response.headers, xml: await response.text() };
  };
  return { send, messages: () => logged.calls.map((call) => (call.arguments[0] as Error).message) };
}

test("without onError, an error is logged and gives an empty 500", async (t) => {
  const { send, messages } = await start(t);
  for (const [path, token] of [["/trips/7", "zoe"], ["/me", "down"], ["/broken", "down"]]) {
    const { status, headers, xml } = await send(path, token);
    assert.deepEqual([status, xml, headers.get("content-type")], [500, "", null]);
  }
  assert.deepEqual(messages(), ["no trips", "no accounts", "no accounts", "broken"]);
});

test("onError answers for handlers and auth.user, with the request", async (t) => {
  const { send, messages } = await start(t, (error, { method, path, params, user }) => {
    if (method === "POST") return reply(undefined, { status: 503, open: "sheet /help", invalidates: ["trips"] });
    return <screen title={`${(error as Error).message} ${path} ${params.id} ${user}`} />;
  });
  const handler = await send("/trips/7");
  assert.equal(handler.status, 500);
  assert.equal(handler.xml, '<screen title="no trips /trips/7 7 zoe"/>');
  const auth = await send("/me", "down");
  assert.equal(auth.status, 500);
  assert.equal(auth.xml, '<screen title="no accounts /me undefined undefined"/>');
  const post = await send("/trips", "zoe", "POST");
  assert.equal(post.status, 503);
  assert.equal(post.headers.get("nav-open"), "sheet /help");
  assert.equal(post.headers.get("cache-group-invalidation"), '"trips"');
  assert.deepEqual(messages(), ["no trips", "no accounts", "no saving"]);
});

test("a public route opens without a user when auth.user throws", async (t) => {
  const { send, messages } = await start(t, () => <screen title="Down" />);
  const { status, xml } = await send("/sign-in", "down");
  assert.deepEqual([status, xml], [200, '<screen title="Sign in"/>']);
  assert.deepEqual(messages(), ["no accounts"]);
});

test("onError may leave an error alone, and may fail itself", async (t) => {
  const { send, messages } = await start(t, (_, { path }) => {
    if (path === "/me") throw new Error("worse");
    return undefined;
  });
  assert.deepEqual([(await send("/trips/7")).status, (await send("/me", "down")).status], [500, 500]);
  assert.deepEqual(messages(), ["no trips", "no accounts", "worse"]);
});

test("an answer below 500 is a refusal, which isn't logged", async (t) => {
  const { send, messages } = await start(t, (_, { method }) => {
    return reply(undefined, { status: method === "POST" ? 409 : 503 });
  });
  assert.equal((await send("/trips", "zoe", "POST")).status, 409);
  assert.deepEqual(messages(), []);
  assert.equal((await send("/trips/7")).status, 503);
  assert.deepEqual(messages(), ["no trips"]);
});
