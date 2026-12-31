---
title: Supabase Auth
---

You need your project's URL and its publishable (or `anon`) key. Neither is a secret. You don't
need the secret (`service_role`) key for any of this. It skips every row-level rule, so it must
never be in a client.

For only email and password, or codes by email, a session cookie needs nothing in the apps. For Google
or Apple sign-in, use [the library and a token](#with-the-supabase-library-and-a-token).

## With a session cookie

For email and password, or codes by email, with no library in the clients. Follow
[cookies.md](cookies.md), and check the password like this, after `npm install @supabase/supabase-js`:

```ts
import { createClient } from "@supabase/supabase-js";

// A new one each time: a client remembers who signed in, and this server has many users.
const supabase = () => createClient(process.env.SUPABASE_URL!, process.env.SUPABASE_KEY!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

/** The user's id, or undefined if the password is wrong. */
export async function checkPassword(email: string, password: string): Promise<string | undefined> {
  const { data, error } = await supabase().auth.signInWithPassword({ email, password });
  if (!error) return data.user.id;
  // 400 is about what the user entered, such as an address that is not confirmed.
  if (error.status === 400) return undefined;
  throw error;
}
```

Supabase only checks who it is, and then the session is yours. So a user who is deleted there stays
signed in here until you end the session. Codes work the same, in two forms: `signInWithOtp`
sends one and `verifyOtp` checks it.

The server's own queries then don't carry the user's token, so row-level rules don't see who is
asking. Filter by user in the server's queries.

## With the Supabase library, and a token

Read [tokens.md](tokens.md) first: it has the component and the server's `tokenChecker`.

**Server**

```ts
const url = process.env.SUPABASE_URL;
if (!url) throw new Error("Set SUPABASE_URL.");

const check = tokenChecker({
  keys: `${url}/auth/v1/.well-known/jwks.json`,
  issuer: `${url}/auth/v1`,
  audience: "authenticated",
  algorithms: ["ES256", "RS256"],
});
```

The user's id is `sub`. This needs asymmetric signing keys. If the `jwks.json` address lists no
keys, the project still signs with a shared secret: switch under JWT signing keys in
the project's settings, rather than copying the secret.

**Clients.** For a rejected token, ask for a new session.

```swift
// Package https://github.com/supabase/supabase-swift. `session` refreshes an expired one, and
// throws when nobody is signed in.
token: { isRejected in
  guard supabase.auth.currentSession != nil else { return nil }
  let session = isRejected ? try await supabase.auth.refreshSession() : try await supabase.auth.session
  return session.accessToken
}
```

```kotlin
// io.github.jan-tennert.supabase:auth-kt, and a Ktor engine. It refreshes in the background.
token = { isRejected ->
    supabase.auth.awaitInitialization()
    if (isRejected && supabase.auth.currentSessionOrNull() != null) supabase.auth.refreshCurrentSession()
    supabase.auth.currentSessionOrNull()?.accessToken
}
```

```dart
// Package supabase_flutter. await Supabase.initialize(…) in main, before runApp.
token: (isRejected) async {
  final auth = Supabase.instance.client.auth;
  if (auth.currentSession == null) return null;
  if (isRejected || auth.currentSession!.isExpired) await auth.refreshSession();
  return auth.currentSession?.accessToken;
}
```

```ts
// Package @supabase/supabase-js. getSession refreshes an expired one.
token: async (isRejected) => {
  const { data } = await supabase.auth.getSession();
  if (!isRejected || !data.session) return data.session?.access_token;
  return (await supabase.auth.refreshSession()).data.session?.access_token;
}
```

The Swift, Kotlin and Dart calls were compiled against Supabase's libraries in December 2026. If one no longer
compiles, look up `auth` in the reference for that library and version.

Google and Apple sign-in return to the app through a link, such as `com.example.app://sign-in`. Add
it under your project's redirect URLs. Follow Supabase's page for the method in that
language: its library receives the link, and the server never sees it.
