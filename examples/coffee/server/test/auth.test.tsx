import assert from "node:assert/strict";
import type { Server } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { HyperServer, reply } from "hyper-native";

const users: Record<string, string> = { "s1": "Zoë", "t1": "Token user" };
const app = new HyperServer<string>({
  auth: {
    user: ({ cookies, token }) => users[cookies.session ?? token ?? ""],
    signedOut: () => <app href="/sign-in" />,
  },
});
app.get("/", ({ user }) => <app href={`/home/${user.length}`} />);
app.get("/me", ({ user }) => <screen title={user} />);
app.public.get("/sign-in", ({ user }) => <screen title={user ?? "Sign in"} />);
app.public.post("/sign-in", () =>
  reply(<app href="/me" />, { cookies: { session: { value: "s1", maxAge: 60 }, theme: "a;b ü" } }));
app.post("/sign-out", () => reply(<app href="/sign-in" />, { cookies: { session: null } }));

let server: Server;
let base: string;
before(async () => {
  server = await app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(() => server.close());

const send = async (method: string, path: string, headers: Record<string, string> = {}) => {
  const response = await fetch(base + path, { method, headers });
  return { status: response.status, headers: response.headers, xml: await response.text() };
};

test("a route needs a user, unless it is public", async () => {
  for (const [method, path] of [["GET", "/"], ["GET", "/me"], ["POST", "/sign-out"]]) {
    const { status, headers, xml } = await send(method, path);
    assert.equal(status, 401);
    assert.equal(headers.get("www-authenticate"), "Bearer");
    assert.equal(xml, '<app href="/sign-in"/>');
  }
  assert.match((await send("GET", "/sign-in")).xml, /Sign in/);
  assert.equal((await send("GET", "/nothing")).status, 404);
});

test("a cookie or a token says who it is", async () => {
  assert.match((await send("GET", "/me", { Cookie: "other=1; session=s1; session=s2" })).xml, /Zoë/);
  assert.match((await send("GET", "/me", { Authorization: "bearer t1" })).xml, /Token user/);
  assert.match((await send("GET", "/sign-in", { Authorization: "Bearer t1" })).xml, /Token user/);
  assert.equal((await send("GET", "/me", { Authorization: "Basic t1" })).status, 401);
  assert.equal((await send("GET", "/me", { Cookie: "session=nobody; %=%; __proto__=x" })).status, 401);
});

test("cookies are set and deleted", async () => {
  const signedIn = (await send("POST", "/sign-in")).headers.getSetCookie();
  assert.deepEqual(signedIn, [
    "session=s1; Path=/; HttpOnly; SameSite=Lax; Max-Age=60",
    "theme=a%3Bb%20%C3%BC; Path=/; HttpOnly; SameSite=Lax",
  ]);
  const overHttps = (await send("POST", "/sign-in", { "X-Forwarded-Proto": "https" })).headers.getSetCookie();
  assert.match(overHttps[0], /; Secure$/);
  const signedOut = (await send("POST", "/sign-out", { Cookie: "session=s1" })).headers.getSetCookie();
  assert.deepEqual(signedOut, ["session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0"]);
});
