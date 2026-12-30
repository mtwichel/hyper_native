import assert from "node:assert/strict";
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { HyperServer, reply, returnTo } from "hyper-native";

// The routes in docs/auth/browser.md, with a sign-in service that knows only one user.

const random = () => randomBytes(32).toString("base64url");
const same = (a: string, b: string) => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));
const appScheme = "com.example.app";
const codes = new Map<string, string>();

/** What the service does with a code: checks the verifier, and forgets the code. */
async function exchange(code: string, verifier: string) {
  const challenge = codes.get(code);
  codes.delete(code);
  return challenge === createHash("sha256").update(verifier).digest("base64url") ? "zoe" : undefined;
}

const app = new HyperServer();
app.post("/sign-in/google", ({ headers }) => {
  const [state, verifier] = [random(), random()];
  const isWeb = headers["hyper-platform"] === "web";
  const url = new URL("https://id.test/authorize");
  url.search = new URLSearchParams({
    client_id: "1", response_type: "code", scope: "openid email", state,
    redirect_uri: `https://shop.test/sign-in/google/${isWeb ? "callback" : "app"}`,
    code_challenge: createHash("sha256").update(verifier).digest("base64url"), code_challenge_method: "S256",
  }).toString();
  return reply(undefined, {
    open: `auth /sign-in/google/callback ${url}`, cookies: { "sign-in": { value: `${state}.${verifier}`, maxAge: 600 } },
  });
});
app.get("/sign-in/google/callback", async ({ query, cookies }) => {
  const done = { "sign-in": null };
  if (query.has("cancelled") || query.get("error") === "access_denied") return reply(undefined, { cookies: done });
  const failed = reply(undefined, { status: 400, cookies: done, message: { text: "Signing in didn't work.", tone: "danger" } });
  const [state = "", verifier = ""] = (cookies["sign-in"] ?? "").split(".");
  if (!state || !same(state, query.get("state") ?? "")) return failed;
  const user = await exchange(query.get("code") ?? "", verifier);
  return user ? reply(<app href="/" />, { cookies: { ...done, session: { value: user, maxAge: 60 } } }) : failed;
});
app.use(returnTo("/sign-in/google/app", `${appScheme}:/sign-in`));

let base: string;
let close: () => void;
before(async () => {
  const server = await app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  close = () => server.close();
});
after(() => close());

/** A phone with a cookie jar, that has opened the page for signing in. */
async function begin(platform = "ios") {
  const response = await fetch(`${base}/sign-in/google`, { method: "POST", headers: { "Hyper-Platform": platform } });
  const [, callback, url] = /^auth (\S+) (.+)$/.exec(response.headers.get("nav-open")!)!;
  const page = new URL(url).searchParams;
  const cookie = response.headers.getSetCookie()[0].split(";")[0];
  const code = random();
  codes.set(code, page.get("code_challenge")!);
  const finish = (query: string) => fetch(`${base}${callback}?${query}`, { headers: { Cookie: cookie } });
  return { page, code, state: page.get("state")!, finish };
}
const session = (response: Response) => response.headers.getSetCookie().find((each) => each.startsWith("session="));

test("the session that started it can finish it", async () => {
  const { page, code, state, finish } = await begin();
  assert.equal(page.get("redirect_uri"), "https://shop.test/sign-in/google/app");
  const back = await fetch(`${base}/sign-in/google/app?code=${code}&state=${state}`, { redirect: "manual" });
  assert.equal(back.headers.get("location"), `com.example.app:/sign-in?code=${code}&state=${state}`);
  const response = await finish(`code=${code}&state=${state}`);
  assert.equal(response.status, 200);
  assert.match(session(response)!, /^session=zoe/);
});

test("a stolen callback is no use to someone else", async () => {
  const victim = await begin();
  const thief = await begin();
  // With the victim's state, and then with the thief's own.
  for (const state of [victim.state, thief.state]) {
    const response = await thief.finish(`code=${victim.code}&state=${state}`);
    assert.equal(response.status, 400);
    assert.equal(session(response), undefined);
  }
});

test("nobody can be signed in to the account of someone else", async () => {
  const attacker = await begin();
  const victim = await begin();
  const injected = await victim.finish(`code=${attacker.code}&state=${attacker.state}`);
  assert.equal(injected.status, 400);
  assert.equal(session(injected), undefined);
  const cold = await fetch(`${base}/sign-in/google/callback?code=${attacker.code}&state=${attacker.state}`);
  assert.equal(cold.status, 400);
});

test("cancelling is not an error", async () => {
  const { finish, state } = await begin("web");
  assert.equal((await finish("cancelled=true")).status, 204);
  assert.equal((await finish(`error=access_denied&state=${state}`)).status, 204);
  assert.equal((await finish(`error=server_error&state=${state}`)).status, 400);
});

test("a service that returns with a form gets the same answer, and can't choose where to", async () => {
  const response = await fetch(`${base}/sign-in/google/app?to=https://evil.test`, {
    method: "POST", redirect: "manual", body: new URLSearchParams({ code: "a b", state: "x\r\nSet-Cookie: a=b" }),
  });
  assert.equal(response.status, 303);
  assert.equal(response.headers.get("location"), "com.example.app:/sign-in?code=a+b&state=x%0D%0ASet-Cookie%3A+a%3Db");
  assert.equal(response.headers.get("set-cookie"), null);
});
