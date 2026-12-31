---
name: add-auth
description: Add sign-in, sign-up, sign-out, accounts, sessions or protected screens to a hyper_native app, with cookies, bearer tokens, Firebase Auth, Supabase Auth, or another service such as Auth0 or Clerk. Use when the user mentions login, users, accounts, Google or Apple sign-in, or when a hyper_native app loops at its sign-in screen or answers 401.
---

# Add sign-in

The server decides who is signed in and what everyone else sees. The library has the two
generic parts, and nothing for any one service:

- **Cookies.** Every client keeps them like a browser. Nothing to set up.
- **Bearer tokens.** You give `HyperView` a function that returns the current token.

## 1. Choose how

| The app needs | Use | Client changes |
| --- | --- | --- |
| Email and password, or codes by email or text | A form and a **session cookie** | None |
| Google, Apple, Discord and other pages to sign in on, or connecting an account | `open="auth"` and a **session cookie** | A manifest entry on Android |
| Passkeys in the app, or the service's own data and files on the device | The service's library and a **bearer token** | One component in each client |

Prefer the cookie when both would do: it works in apps that are already installed. It does not
matter where the accounts are. A form can post to your server, which asks Firebase or Supabase
whether the password is right.

Ask the user which service and which sign-in methods, unless they said. Then read one guide:

- [references/cookies.md](references/cookies.md): sessions and forms. Also for a service, whenever
  you choose the cookie. Has accounts of your own, too.
- [references/visitors.md](references/visitors.md): when people can use the app before they sign in, and keep what they
  did, such as a bag. Has a session for everyone, and replaces the one in `cookies.md`.
- [references/browser.md](references/browser.md): a sign-in page of Google, Apple or another service, with
  `state` and PKCE. Never leave out either, or the tests for them.
- [references/firebase.md](references/firebase.md)
- [references/supabase.md](references/supabase.md)
- Another service: [references/tokens.md](references/tokens.md), with that service's issuer, audience
  and keys from its own documentation.

Creating the project at the service, its keys and its settings are the user's to do. Say exactly
what you need from them. Never ask for a secret in the chat: name the environment variable, have
them put it in `.env`, and check that git ignores that file. To load it, change the `dev`
script to `INSPECT=1 tsx watch --env-file=.env server/src/main.ts`. A host has its own page for variables.

## 2. The server, the same for all

```tsx
const app = new HyperServer<User>({
  auth: {
    user: ({ cookies, token }) => findUser(cookies.session),   // or by token
    signedOut: () => <app href="/sign-in" />,
  },
});

app.get("/", ({ user }) => <views.Shell user={user} />);        // needs a user
app.public.get("/sign-in", () => <views.SignInScreen />);       // doesn't
```

- Every route needs a user unless you add it to `app.public`. Keep it that way round.
- `user` returns undefined for a bad cookie or token. If it throws, that is a 500, or what `onError`
  makes of it: right when the service can't be reached, wrong when a token has expired.
- A public route opens even when `user` throws. There `user` is then undefined, as for someone who is
  not signed in, and the error is logged.
- **Whose is it?** Being signed in is not enough. Look things up by the user too, as in
  `store.trip(params.id, user.id)`, and answer 404 for someone else's.
- Signing in and out both answer with an `<app>`, which replaces everything on screen. That is
  also what keeps the last user's screens from the next one.
- A cache group or `<update>` never reaches another user's device. There is no server push.

## 3. Check

Write server tests, where each `TestClient` has its own cookies and so is one person: no session gets a 401 with the `<app>`, a wrong password a 422, and one user
gets a 404 for another's things. Then, with `run-and-debug`, in **every** client:

1. Sign in, then close the app completely and open it. You are still signed in.
2. Sign out. Sign in as someone else. Nothing of the first user shows.
3. Delete the session on the server, or let the token expire, then tap something. A cookie leads to the
   sign-in screen. A token is replaced, and the tap simply works.

| What you see | Look at |
| --- | --- |
| Signing in works, and then the sign-in screen is back | The cookie was refused. `secure: true` over plain http, or a `domain` that is not this server's |
| "answered with <app>, not a <screen>" | The same. The first screen after signing in got a 401 |
| Signed out whenever the app restarts | The cookie has no `maxAge` |
| Every request appears twice | The token is rejected each time. The issuer or audience is wrong, or the server's clock |
| Works on your computer and not when hosted | Sessions in memory, gone with each restart. Keep them in a database |
