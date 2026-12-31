---
title: Signing in
---

Your server decides who is signed in, and what everyone else sees. The libraries have two generic
parts for it, and nothing for any one service:

- **Cookies.** Every client keeps them like a browser. There is nothing to set up in the apps.
- **Bearer tokens.** You give `HyperView` a function that returns the current token.

Release 0.1.0 has neither. You need a later one.

## Choose a way

| Your app needs | Use | Changes in the apps |
| --- | --- | --- |
| Email and password, or codes by email or text | A form and a session cookie | None |
| Google, Apple, Discord and other pages to sign in on | That page in the browser, and a session cookie | None on iOS and the web, a manifest entry on Android |
| Passkeys in the app, or a service's own data and files on the device | The service's library and a bearer token | One component each to sign in and out |

When both would do, prefer the cookie: it works in apps that are already installed. Where the accounts
are doesn't matter, since your server can ask Firebase or Supabase whether a password is right.

| Guide | For |
| --- | --- |
| [Cookies](cookies.md) | Sessions and a sign-in form, with accounts of your own or at a service |
| [Visitors](visitors.md) | A bag or a draft from before signing in, which is still there afterwards |
| [In the browser](browser.md) | Google, Apple and other sign-in pages, with `state` and PKCE |
| [Firebase](firebase.md) | Firebase Auth, with a token or a cookie |
| [Supabase](supabase.md) | Supabase Auth, with a token or a cookie |
| [Tokens](tokens.md) | Any other service, and the sign-in component for each client |

## The server

This part is the same for all of them:

```tsx
const app = new HyperServer<User>({
  auth: {
    // Who sent this request, or undefined.
    user: ({ cookies, token }) => findUser(cookies.session, token),
    // What everyone else gets, with a 401.
    signedOut: () => <app href="/sign-in" />,
  },
});

app.get("/", ({ user }) => <views.Shell user={user} />);        // needs a user
app.public.get("/sign-in", () => <views.SignInScreen />);       // doesn't
```

- **Every route needs a user** unless you add it to `app.public`, so a forgotten one is closed, not open.
- **Return undefined for a bad cookie or token.** If `user` throws, the answer is a 500, or what
  `onError` makes of it. That is right when the service can't be reached, and wrong when a token has expired.
- **A public route opens even when `user` throws**, so the sign-in screen survives an outage. `user` is then
  undefined, the same as for someone who is not signed in, and the error is logged.
- **Check whose it is.** Being signed in is not enough. Look things up by the user too, as in
  `store.trip(params.id, user.id)`, and answer 404 for someone else's.
- **Answer signing in and out with an `<app>`.** It replaces everything on screen, so nothing of the last
  user is left for the next one.

Images load without the cookie or the token. For private ones, use signed URLs that expire.

Keep secrets in environment variables. For a local `.env` file, have git ignore it, and add
`--env-file=.env` after `tsx watch` in the `dev` script.

## Check it

In every client:

1. Sign in, close the app completely, and open it. You are still signed in.
2. Sign out, and sign in as someone else. Nothing of the first user shows.
3. End the session on the server, or let the token expire, then tap something. Without a session you
   get the sign-in screen. A token is renewed, and the tap simply works.

[The inspector](../../README.md#see-the-requests) shows each request with its cookies and tokens, so use it only
in development.

| What you see | Look at |
| --- | --- |
| Signing in works, and then the sign-in screen is back | The cookie was refused: `secure: true` over plain http, or a `domain` that is not this server's |
| `answered with <app>, not a <screen>` | The same. The first screen after signing in got a 401 |
| Signed out whenever the app restarts | The cookie has no `maxAge` |
| Every request appears twice | The token is rejected each time: a wrong issuer or audience, or the server's clock |
| Works on your computer, but not when hosted | Sessions in memory, gone with each restart. Keep them in a database |

[The protocol](../protocol.md#signing-in) has the exact rules.
