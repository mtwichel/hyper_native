---
title: Sessions with a cookie
---

A form posts to your server, and the answer sets a cookie. Every client keeps it like a browser, so
the apps need no changes.

The cookie holds a long random id and nothing else. What it means is on the server, so signing
out really ends it.

## Sessions

`server/src/sessions.ts`. In memory here: use a table with the same three columns before
hosting, or everyone is signed out by each restart.

```ts
import { createHash, randomBytes } from "node:crypto";

const days = 60;
export const maxAge = days * 24 * 60 * 60;

// Only a hash is kept, so a leaked table opens no accounts.
const hash = (id: string) => createHash("sha256").update(id).digest("hex");

export class Sessions {
  private rows = new Map<string, { userId: string; expires: number }>();

  /** The value for the cookie. */
  create(userId: string) {
    const id = randomBytes(32).toString("base64url");
    this.rows.set(hash(id), { userId, expires: Date.now() + maxAge * 1000 });
    return id;
  }

  userId(id: string | undefined) {
    const row = id ? this.rows.get(hash(id)) : undefined;
    return row && row.expires > Date.now() ? row.userId : undefined;
  }

  end(id: string | undefined) {
    if (id) this.rows.delete(hash(id));
  }
}
```

## Routes

```tsx
app.public.get("/sign-in", () => <views.SignInScreen />);

app.public.post("/sign-in", async ({ form }) => {
  const email = form.get("email")?.trim().toLowerCase() ?? "";
  const userId = await checkPassword(email, form.get("password") ?? "");
  // The same words for an unknown address and a wrong password.
  if (!userId) return reply(<views.SignInScreen email={email} error="That email and password don't match." />, { status: 422 });
  return reply(<views.Shell />, { cookies: { session: { value: sessions.create(userId), maxAge } } });
});

app.public.post("/sign-out", ({ cookies }) => {
  sessions.end(cookies.session);
  return reply(<app href="/sign-in" />, { cookies: { session: null } });
});
```

Cookies are `HttpOnly`, `SameSite=Lax` and `Path=/`, and `Secure` when the request came over
https. Leave those as they are.

```tsx
export const SignInScreen = ({ email = "", error }: { email?: string; error?: string }) => (
  <screen title="Sign in" title-display="large">
    <form id="sign-in" post="/sign-in">
      <list>
        <section>
          <text-field name="email" label="Email" kind="email" value={email} />
          <text-field name="password" label="Password" kind="password" error={error} />
        </section>
        <section><button label="Sign in" style="primary" submit /></section>
      </list>
    </form>
  </screen>
);
```

A sign-out button is `<button label="Sign out" role="destructive" post="/sign-out" />`.

## Where the password is checked

`checkPassword` is yours to write, and there are two places it can look.

**At Firebase or Supabase:** see "With a session cookie" in the [Firebase](firebase.md#with-a-session-cookie)
or [Supabase](supabase.md#with-a-session-cookie) guide.

**In your own table:** store `await hashPassword(password)`, never the password.

```ts
import { randomBytes, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";

const derive = promisify<string, Buffer, number, Buffer>(scrypt);

export async function hashPassword(password: string) {
  const salt = randomBytes(16);
  return `${salt.toString("hex")}:${(await derive(password, salt, 64)).toString("hex")}`;
}

export async function isPassword(password: string, stored: string) {
  const [salt, key] = stored.split(":").map((part) => Buffer.from(part, "hex"));
  return timingSafeEqual(key, await derive(password, salt, 64));
}
```

For an unknown address, check against some fixed hash anyway, so that the time taken gives nothing
away. Before real users come, this also needs a limit on attempts, a way to reset a password,
and proof that an email address is theirs. A service has all three, so prefer one
unless you are ready to build them.
