---
title: Signing in on a page in the browser
---

For Google, Apple, Discord and others that sign people in on a page of their own, and to connect an
account there. The app opens the page in the system's browser for this, and comes back by itself.
Your server does the rest, and ends with a [session cookie](cookies.md#sessions) as usual. The apps
need no library.

This is OAuth's authorization code flow, with your server as the client:

1. A button posts to your server. That makes a `state` and a PKCE verifier, keeps both in a cookie, and
   answers with the address of the page.
2. The app opens it. The user signs in, and the service sends the browser back with a `code`.
3. The app asks your server for the callback path, with everything the browser was given.
4. Your server checks the `state`, trades the `code` for the user, and answers with the `<app>`.

## Routes

```tsx
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { returnTo } from "hyper-native";

const random = () => randomBytes(32).toString("base64url");
const same = (a: string, b: string) => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));

app.public.post("/sign-in/google", ({ headers }) => {
  const [state, verifier] = [random(), random()];
  const isWeb = headers["hyper-platform"] === "web";
  const url = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  url.search = new URLSearchParams({
    client_id: process.env.GOOGLE_CLIENT_ID!, response_type: "code", scope: "openid email", state,
    redirect_uri: `${process.env.PUBLIC_URL}/sign-in/google/${isWeb ? "callback" : "app"}`,
    code_challenge: createHash("sha256").update(verifier).digest("base64url"), code_challenge_method: "S256",
  }).toString();
  return reply(undefined, {
    open: `auth /sign-in/google/callback ${url}`,
    cookies: { "sign-in": { value: `${state}.${verifier}`, maxAge: 600 } },
  });
});

app.public.get("/sign-in/google/callback", async ({ query, cookies }) => {
  const done = { "sign-in": null };
  // They closed the page, or said no on it. They are still on the screen they came from.
  if (query.has("cancelled") || query.get("error") === "access_denied") return reply(undefined, { cookies: done });

  const failed = reply(undefined, { status: 400, cookies: done, message: { text: "Signing in didn't work.", tone: "danger" } });
  const [state = "", verifier = ""] = (cookies["sign-in"] ?? "").split(".");
  if (!state || !same(state, query.get("state") ?? "")) return failed;
  const userId = await exchange(query.get("code") ?? "", verifier);
  if (!userId) return failed;
  return reply(<views.Shell />, { cookies: { ...done, session: { value: sessions.create(userId), maxAge } } });
});

// The way back into the iOS and Android apps.
app.use(returnTo("/sign-in/google/app", "com.example.app:/sign-in"));
```

The button is `<button label="Continue with Google" post="/sign-in/google" />`.

`exchange` is yours to write. It posts the `code`, the `verifier` as `code_verifier`, the client secret and **the
same `redirect_uri`** to the service, which you can work out again from `hyper-platform`. Then it reads the
user from the ID token, after checking that as in [Tokens](tokens.md). Find people by the service's own id for
them (`sub`), not by email, which can change hands.

## Only the one who started it

A callback is only an address. Another app on the phone may have claimed your scheme and read it, and
anyone can send your user a link that looks like one. Three things make both useless:

- **`state`** ties the callback to the one who started. Without it, an attacker signs in as themselves,
  stops at the callback, and gets your user to open it. The user is then in the attacker's account, and
  what they enter there is the attacker's to read. The client refuses a callback whose `state` is not the
  one in the address it opened, or when it opened none. It doesn't open an address without one.
- **The cookie** is what your server compares it with. It is in the app, or in that one browser, and nowhere
  else. Always check it: on the web anyone can open your callback path directly, and there the client can't
  know that it is one.
- **PKCE** ties the `code` to your server's verifier. A stolen code is worth nothing without it, and the
  verifier never leaves your server and its cookie. The cookie is `HttpOnly`, and lives for ten minutes.

Use each `state` once: every answer above deletes the cookie. Never take where to go next from the
callback's query. Write tests for a callback with someone else's `state`, one with no cookie, and one with
someone else's `code`. The server's own log leaves out the query, and so the codes. Keep it that way in a log of
yours, and check what a proxy or a host in front of the server keeps.

## Where it comes back to

Register both addresses at the service, `…/callback` for the web and `…/app` for the apps. A service that takes
an app's own scheme can return to that directly, without `returnTo`.

| Client | Set up |
| --- | --- |
| iOS | Nothing, if the scheme is the bundle ID. For another, `HyperView(…, authScheme: "com.example.app")`. |
| Android | The activity below, in the app's manifest |
| Flutter | Both of these. Its activity is `dev.hypernative.flutter.SignInReturnActivity`. |
| Web | Nothing. The page itself goes to the service and comes back to the callback path. |

```xml
<activity android:name="dev.hypernative.ui.SignInReturnActivity" android:exported="true"
          android:theme="@android:style/Theme.Translucent.NoTitleBar">
    <intent-filter>
        <action android:name="android.intent.action.VIEW" />
        <category android:name="android.intent.category.DEFAULT" />
        <category android:name="android.intent.category.BROWSABLE" />
        <data android:scheme="com.example.app" />
    </intent-filter>
</activity>
```

A scheme is lower case, and has letters, digits, dots, `+` and `-`, but no `_`. Use one that is yours, such as
your domain backwards.

**Apple** returns with a form when you ask for a name or an email. A form from another site carries no `Lax`
cookie, so on the web too, let it come to `returnTo`, which turns it into an address:
`returnTo("/sign-in/apple/web", "/sign-in/apple/callback")`.

A service that puts tokens after a `#` instead of a `code` in the query does not work with this.

## Check it

1. Sign in, in every client.
2. Close the page instead. You are on the same screen, and no error shows.
3. On Android, turn on "Don't keep activities" and sign in again.
4. With nobody signing in, open `com.example.app:/sign-in?code=x&state=y` on the phone. Nothing happens.
