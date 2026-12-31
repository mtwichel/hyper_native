---
title: Firebase Auth
---

You need a Firebase project with your sign-in methods turned on, and its project id, which is not a
secret. For Google or Apple sign-in, use the library and a token. For only email and password, a
[session cookie](#with-a-session-cookie) needs nothing in the apps.

## With the Firebase library, and a token

Read [tokens.md](tokens.md) first: it has the component and the server's `tokenChecker`.

**Server**

```ts
const project = process.env.FIREBASE_PROJECT_ID;
if (!project) throw new Error("Set FIREBASE_PROJECT_ID.");

const check = tokenChecker({
  keys: "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  issuer: `https://securetoken.google.com/${project}`,
  audience: project,
  algorithms: ["RS256"],
});
```

The user's id is `sub`. This needs no service account. For blocking users or reading them on the
server, use `firebase-admin`, which does need one.

**Clients.** Firebase refreshes tokens by itself, and `isRejected` maps straight to its force flag.

```swift
// Package https://github.com/firebase/firebase-ios-sdk, product FirebaseAuth.
// FirebaseApp.configure() in the App's init, before the first request.
token: { isRejected in try await Auth.auth().currentUser?.getIDToken(forcingRefresh: isRejected) }
```

```kotlin
// Plugin com.google.gms.google-services, the Firebase BoM, firebase-auth, and
// kotlinx-coroutines-play-services for await().
token = { isRejected -> FirebaseAuth.getInstance().currentUser?.getIdToken(isRejected)?.await()?.token }
```

```dart
// Packages firebase_core and firebase_auth. await Firebase.initializeApp(…) in main, before runApp.
token: (isRejected) => FirebaseAuth.instance.currentUser?.getIdToken(isRejected),
```

```ts
// Package firebase. const auth = getAuth(initializeApp(…)), before mount.
token: async (isRejected) => {
  await auth.authStateReady();
  return auth.currentUser?.getIdToken(isRejected);
}
```

Register each app in the Firebase console with its app id, and add the file it gives you:
`GoogleService-Info.plist` in `ios/App/`, `google-services.json` in `android/app/`. For Flutter,
`flutterfire configure` does both. The Swift and Kotlin projects are ordinary, so follow Firebase's
[iOS](https://firebase.google.com/docs/ios/setup) and
[Android](https://firebase.google.com/docs/android/setup) setup for current versions, and its page
for each sign-in method for `signIn()`. Apple requires its own sign-in, or an equal one, beside most
others.

On iOS, a user is kept in the keychain, which outlives deleting the app.

## With a session cookie

For email and password with no library in the clients. Follow [cookies.md](cookies.md), and check
the password like this:

```ts
/** The user's id, or undefined if the password is wrong. */
export async function checkPassword(email: string, password: string): Promise<string | undefined> {
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${process.env.FIREBASE_API_KEY}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  if (response.ok) return (await response.json()).localId;
  // 400 is about what the user entered. Anything else is about the setup.
  if (response.status === 400) return undefined;
  throw new Error(`Firebase answered ${response.status}.`);
}
```

Firebase only checks who it is, and then the session is yours. So disabling someone in the
console does not end a session here: end it in your own table too. A 400 is also what a wrong API key
gives, so if every password is refused, print the response's `error.message`.

To use the library for Google sign-in but a cookie from then on, set the cookie in `post="/session"`,
where the token has just been checked.
