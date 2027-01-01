import assert from "node:assert/strict";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { type TestContext, test } from "node:test";
import { HyperServer, reply, ValueKey, withCookies, type Middleware, type RawResponse } from "hyper-native";

// The code in docs/auth/visitors.md, with a shop of the simplest kind.

const maxAge = 60 * 24 * 60 * 60;

interface Visit {
  owner: string;
  userId?: string;
}
const newVisitor = (): Visit => ({ owner: `visitor-${randomUUID()}` });

const hash = (id: string) => createHash("sha256").update(id).digest("hex");

class Sessions {
  rows = new Map<string, { visit: Visit; expires: number }>();

  create(visit: Visit) {
    const id = randomBytes(32).toString("base64url");
    this.rows.set(hash(id), { visit, expires: Date.now() + maxAge * 1000 });
    return id;
  }

  find(id: string | undefined) {
    const row = id ? this.rows.get(hash(id)) : undefined;
    return row && row.expires > Date.now() ? row.visit : undefined;
  }

  end(id: string | undefined) {
    if (id) this.rows.delete(hash(id));
  }
}

const currentVisit = new ValueKey<Visit>("visit");

const visits = (sessions: Sessions): Middleware => async (request, next) => {
  let visit = sessions.find(request.cookies.session);
  let id: string | undefined;
  const isStart = request.headers["hyper-request"] === "app" || !["GET", "HEAD"].includes(request.method);
  if (!visit && isStart) id = sessions.create((visit = newVisitor()));
  request.values.set(currentVisit, visit ?? newVisitor());
  const response = await next();
  return id ? withCookies(response, request, { session: { value: id, maxAge } }) : response;
};

function start(t: TestContext) {
  const sessions = new Sessions();
  const bags = new Map<string, string[]>();
  const bag = (owner: string) => bags.get(owner) ?? [];
  const app = new HyperServer<string>({
    log: false,
    auth: { user: ({ values }) => values.get(currentVisit).userId, signedOut: () => <app href="/sign-in" /> },
  });
  app.use(visits(sessions));
  app.public.get("/", () => <app href="/bag" />);
  app.public.get("/bag", ({ values }) => <screen title={bag(values.get(currentVisit).owner).join(" ")} />);
  app.public.post("/bag", ({ form, values }) => {
    const { owner } = values.get(currentVisit);
    bags.set(owner, [...bag(owner), form.get("drink") ?? ""]);
    return reply(undefined, { invalidates: ["bag"] });
  });
  app.get("/orders", ({ user }) => <screen title={user} />);
  app.public.post("/sign-in", ({ form, cookies, values }) => {
    const userId = form.get("name");
    if (!userId) return reply(undefined, { status: 422 });
    const visit = values.get(currentVisit);
    if (!visit.userId) {
      bags.set(userId, [...bag(userId), ...bag(visit.owner)]);
      bags.delete(visit.owner);
    }
    sessions.end(cookies.session);
    const session = { value: sessions.create({ owner: userId, userId }), maxAge };
    return reply(<app href="/bag" />, { cookies: { session } });
  });
  app.public.post("/sign-out", ({ cookies }) => {
    sessions.end(cookies.session);
    return reply(<app href="/bag" />, { cookies: { session: null } });
  });

  /** An app with its own cookie. */
  const phone = (cookie = "") => {
    const seen: string[] = [];
    const send = async (method: string, path: string, { kind = "screen", form, headers = {} }: { kind?: string; form?: Record<string, string>; headers?: Record<string, string> } = {}) => {
      const response = await app.fetch(new Request(`https://shop.test${path}`, {
        method, body: form && new URLSearchParams(form), headers: { "Hyper-Request": kind, ...(cookie ? { Cookie: cookie } : {}), ...headers },
      }));
      for (const each of response.headers.getSetCookie()) {
        seen.push(each);
        cookie = /Max-Age=0/.test(each) ? "" : each.split(";")[0];
      }
      return { status: response.status, xml: await response.text() };
    };
    return { send, seen, cookie: () => cookie, bag: async () => /title="(.*)"/.exec((await send("GET", "/bag")).xml)?.[1] };
  };
  return { app, sessions, phone };
}

test("a visitor gets a session with the first request, and keeps it", async (t) => {
  const { phone } = start(t);
  const visitor = phone();
  await visitor.send("GET", "/", { kind: "app" });
  assert.match(visitor.seen[0], /^session=[\w-]{43}; .*Max-Age=5184000; Secure$/);
  await visitor.send("POST", "/bag", { form: { drink: "latte" } });
  // After closing the app, which keeps its cookies.
  const later = phone(visitor.cookie());
  await later.send("GET", "/", { kind: "app" });
  assert.equal(await later.bag(), "latte");
  assert.deepEqual([visitor.seen.length, later.seen.length], [1, 0]);
  assert.equal(await phone().bag(), "");
});

test("several first requests at once end up with one session", async (t) => {
  const { phone, sessions } = start(t);
  const visitor = phone();
  await Promise.all([
    visitor.send("GET", "/bag"), visitor.send("GET", "/", { kind: "app" }), visitor.send("GET", "/bag"),
    visitor.send("GET", "/theme", { kind: "theme" }), visitor.send("GET", "/", { kind: "page" }),
  ]);
  assert.deepEqual([visitor.seen.length, sessions.rows.size], [1, 1]);
  await visitor.send("POST", "/bag", { form: { drink: "latte" } });
  assert.equal(await visitor.bag(), "latte");
  assert.equal(sessions.rows.size, 1);
});

test("a bag survives signing in, and the session gets a new id", async (t) => {
  const { phone } = start(t);
  const visitor = phone();
  await visitor.send("GET", "/", { kind: "app" });
  await visitor.send("POST", "/bag", { form: { drink: "latte" } });
  assert.equal((await visitor.send("GET", "/orders")).status, 401);
  const old = visitor.cookie();
  assert.equal((await visitor.send("POST", "/sign-in", { form: { name: "" } })).status, 422);
  assert.equal(visitor.cookie(), old);

  await visitor.send("POST", "/sign-in", { form: { name: "zoe" } });
  assert.notEqual(visitor.cookie(), old);
  assert.equal(await visitor.bag(), "latte");
  assert.equal((await visitor.send("GET", "/orders")).status, 200);
  const thief = phone(old);
  assert.equal(await thief.bag(), "");
  assert.equal((await thief.send("GET", "/orders")).status, 401);

  // As the first thing an app does, with a bag from another device.
  const other = phone();
  await other.send("POST", "/bag", { form: { drink: "mocha" } });
  await other.send("POST", "/sign-in", { form: { name: "zoe" } });
  assert.equal(await other.bag(), "latte mocha");
  const direct = phone();
  await direct.send("POST", "/sign-in", { form: { name: "zoe" } });
  assert.equal(await direct.bag(), "latte mocha");

  await other.send("POST", "/sign-out");
  assert.deepEqual([other.cookie(), await other.bag(), await visitor.bag()], ["", "", "latte mocha"]);
});

test("nothing that a client sends counts as a value or a session of its own", async (t) => {
  const { app, phone } = start(t);
  const zoe = phone();
  await zoe.send("POST", "/sign-in", { form: { name: "zoe" } });
  const forger = phone("session=chosen; visit=zoe; currentVisit=zoe");
  const forged = { visit: "zoe", currentVisit: '{"userId":"zoe"}', values: "zoe", "x-visit": "zoe" };
  assert.equal((await forger.send("GET", "/orders?visit=zoe&userId=zoe", { headers: forged })).status, 401);
  await forger.send("GET", "/", { kind: "app" });
  assert.match(forger.cookie(), /^session=[\w-]{43}$/);

  const [mine, same] = [new ValueKey<string>("same"), new ValueKey<string>("same")];
  app.use((request, next) => {
    request.values.set(mine, "mine");
    return next();
  });
  app.public.get("/same", ({ values }) => <text>{`${values.get(mine)} ${values.has(same)}`}</text>);
  app.public.get("/other", ({ values }) => <text>{values.get(same)}</text>);
  assert.equal((await phone().send("GET", "/same")).xml, "<text>mine false</text>");
  const errors = t.mock.method(console, "error", () => {}).mock;
  assert.equal((await phone().send("GET", "/other")).status, 500);
  assert.match(String(errors.calls[0].arguments[0]), /No middleware has set "same"/);
});

test("withCookies leaves a cookie of the route alone, whatever the case of the header", async (t) => {
  const request = { headers: {}, url: new URL("http://shop.test/") } as Parameters<typeof withCookies>[1];
  const answer: RawResponse = { status: 200, headers: { "set-cookie": "a=route; Path=/" } };
  assert.deepEqual(withCookies(answer, request, { a: "1", b: "2" }).headers, {
    "set-cookie": ["a=route; Path=/", "b=2; Path=/; HttpOnly; SameSite=Lax"],
  });
});
