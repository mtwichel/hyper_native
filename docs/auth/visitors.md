---
title: Visitors without an account
---

Someone can fill a bag before signing in, and still has it afterwards. For that, everyone gets a session with the
first request, and signing in changes whose it is.

It needs three things: a session that may have no user, a middleware that finds or starts it, and a sign-in that takes over what
the visitor had.

## Sessions

`server/src/sessions.ts`, instead of the one for [signed-in users only](cookies.md#sessions). In memory here: use a table before hosting.

```ts
import { createHash, randomBytes, randomUUID } from "node:crypto";

const days = 60;
export const maxAge = days * 24 * 60 * 60;

/** Someone who uses the app. `owner` is whose bag it is: the visitor's own, or the user's once there is one. */
export interface Visit {
  owner: string;
  userId?: string;
}
export const newVisitor = (): Visit => ({ owner: `visitor-${randomUUID()}` });

// Only a hash is kept, so a leaked table opens no accounts.
const hash = (id: string) => createHash("sha256").update(id).digest("hex");

export class Sessions {
  private rows = new Map<string, { visit: Visit; expires: number }>();

  /** The value for the cookie. */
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
```

## The middleware

`server/src/visits.ts`:

```ts
import { ValueKey, withCookies, type Middleware } from "hyper-native";
import { maxAge, newVisitor, type Sessions, type Visit } from "./sessions.ts";

export const currentVisit = new ValueKey<Visit>("visit");

export const visits = (sessions: Sessions): Middleware => async (request, next) => {
  let visit = sessions.find(request.cookies.session);
  let id: string | undefined;
  const isStart = request.headers["hyper-request"] === "app" || !["GET", "HEAD"].includes(request.method);
  if (!visit && isStart) id = sessions.create((visit = newVisitor()));
  request.values.set(currentVisit, visit ?? newVisitor());
  const response = await next();
  return id ? withCookies(response, request, { session: { value: id, maxAge } }) : response;
};
```

- **A `ValueKey` hands something from middleware to routes, with its type.** Routes, `auth.user` and `onError` read it with
  `values.get(currentVisit)`. Only code that has this very key can set it. Don't put such a thing in a header of the request:
  a client can send any header.
- **Only the first request of an app starts a session, or a change.** An app that shows its copies asks for the shell and a screen
  at the same time. If both answers set a cookie, the last one would win, and what the other session has would be lost. Any other `get`
  without a session sees an empty bag, and sets no cookie. Two changes at once would still start two sessions, but an app has
  normally heard from the server before anyone can tap.
- **An id that the server doesn't know is never used.** The visitor gets a new one, so nobody can choose it for them.
- `withCookies` leaves a cookie alone that the route has set, such as the new one after signing in.
- The cookie has a `maxAge`, so the visitor keeps it after closing the app.

A row for each visitor adds up, so delete those that have expired.

## Routes

```tsx
const app = new HyperServer<User>({
  auth: {
    user: ({ values }) => findUser(values.get(currentVisit).userId),
    signedOut: () => <app href="/sign-in" />,
  },
});
app.use(visits(sessions));

app.public.get("/", () => <views.Shell />);
app.public.get("/bag", ({ values }) =>
  reply(<views.BagScreen drinks={store.bag(values.get(currentVisit).owner)} />, { groups: ["bag"] }));
app.public.post("/bag", ({ form, values }) => {
  store.add(values.get(currentVisit).owner, form.get("drink") ?? "");
  return reply(undefined, { invalidates: ["bag"] });
});
app.get("/orders", ({ user }) => <views.OrdersScreen user={user} />);      // needs an account
```

What a visitor may use is in `app.public`. All else still needs a user.

## Signing in

```tsx
app.public.post("/sign-in", async ({ form, cookies, values }) => {
  const email = form.get("email")?.trim().toLowerCase() ?? "";
  const userId = await checkPassword(email, form.get("password") ?? "");
  if (!userId) return reply(<views.SignInScreen email={email} error="That email and password don't match." />, { status: 422 });

  const visit = values.get(currentVisit);
  // Only what a visitor had. Someone who changes accounts leaves theirs behind.
  if (!visit.userId) store.moveBag(visit.owner, userId);
  // A new id, since someone else may have known the old one.
  sessions.end(cookies.session);
  const session = { value: sessions.create({ owner: userId, userId }), maxAge };
  return reply(<views.Shell />, { cookies: { session } });
});

app.public.post("/sign-out", ({ cookies }) => {
  sessions.end(cookies.session);
  return reply(<views.Shell />, { cookies: { session: null } });
});
```

`moveBag` adds the visitor's drinks to those that the user has already, maybe from another device, and empties the visitor's.

**Always give the session a new id when someone signs in.** If the old id became the user's, then whoever put it in this
browser, or saw it before, would be signed in too.

## Check it

1. Fill a bag, close the app completely, and open it. The bag is still full.
2. Sign in. The bag is the same, and has what the account had before.
3. Sign out. The bag is empty.
4. In a test, sign in and use the old cookie. It opens nothing.
