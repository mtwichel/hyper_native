---
title: Bearer tokens from a service
---

The service's library signs the user in on the device and gives the app a token. The client sends
it with every request, and your server checks it. For
[Firebase](firebase.md) and [Supabase](supabase.md), start with their guide. For another service, such as
Auth0 or Clerk, take the address of its keys, the issuer and the audience from its documentation.

## Check the token on the server

`npm install jose`, then `server/src/token.ts`:

```ts
import { createRemoteJWKSet, errors, jwtVerify, type JWTPayload } from "jose";

/** Checks tokens with the service's public keys, which it fetches and keeps. */
export function tokenChecker({ keys, ...claims }: { keys: string; issuer: string; audience: string; algorithms: string[] }) {
  const keySet = createRemoteJWKSet(new URL(keys));
  return async (token: string | undefined): Promise<JWTPayload | undefined> => {
    if (!token) return undefined;
    try {
      return (await jwtVerify(token, keySet, claims)).payload;
    } catch (error) {
      // The service can't be reached. That says nothing about the token.
      const isOutage = !(error instanceof errors.JOSEError) || ["ERR_JWKS_TIMEOUT", "ERR_JOSE_GENERIC"].includes(error.code);
      if (isOutage) throw error;
      return undefined;
    }
  };
}
```

Then, where you create the `HyperServer`, with `check` made by `tokenChecker`:

```tsx
auth: {
  user: async ({ token }) => {
    const claims = await check(token);
    return claims?.sub ? { id: claims.sub, email: String(claims.email ?? "") } : undefined;
  },
  signedOut: () => <app href="/sign-in" />,
},
```

Always check the issuer, the audience and the algorithm. Without the audience, a token that the
same service gave to another app would open yours.

A token stays valid until it expires, usually an hour, even after signing out elsewhere. For
something that can't wait, such as a blocked user, look the user up in your own table as well.

## Give the client the token

Return null when nobody is signed in. `isRejected` is true after a 401: get a new token then. The
client asks for each request, so let the service's library do the caching.

```swift
HyperView(url: url, registry: .app, token: { isRejected in try await currentToken(refresh: isRejected) })
```

```kotlin
HyperView(BuildConfig.SERVER, registry, token = { isRejected -> currentToken(refresh = isRejected) })
```

```dart
HyperView(url: Uri.parse(_server), registry: _registry, token: (isRejected) => currentToken(refresh: isRejected))
```

```ts
mount(document.body, { registry, token: (isRejected) => currentToken(isRejected) });
```

## Sign in with a component

The service's library needs native code, so signing in is a component. It runs the library, and then
its own control, which is the first request with the new token:

```tsx
<screen title="Welcome">
  <service-sign-in label="Continue with Google" post="/session" />
</screen>

app.post("/session", ({ user }) => <views.Shell user={user} />);
app.public.post("/sign-out", () => <app href="/sign-in" />);
```

`/session` is not public: a request without a good token gets the sign-in screen again.

```swift
struct ServiceSignIn: View {
  let node: Node
  @State private var error: String?
  @State private var isBusy = false

  var body: some View {
    VStack(alignment: .leading) {
      Button(node.string("label") ?? "Sign in") {
        isBusy = true
        Task {
          defer { isBusy = false }
          do {
            try await signIn()        // the service's library
            error = nil
            node.perform()
          } catch { self.error = "Signing in didn't work. Please try again." }
        }
      }
      .disabled(isBusy || node.isBusy)
      if let error { Text(error).font(.footnote).foregroundStyle(.red) }
    }
  }
}
registry.component("service-sign-in", handlesTaps: true) { ServiceSignIn(node: $0) }
```

```kotlin
@Composable
fun ServiceSignIn(node: Node) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var error by remember { mutableStateOf<String?>(null) }
    var isBusy by remember { mutableStateOf(false) }
    Column(Modifier.padding(16.dp)) {
        Button(enabled = !isBusy && !node.isBusy, onClick = {
            isBusy = true
            scope.launch {
                try {
                    signIn(context)       // the service's library
                    error = null
                    node.perform()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = "Signing in didn't work. Please try again."
                } finally {
                    isBusy = false
                }
            }
        }) { Text(node.string("label") ?: "Sign in") }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }
}
component("service-sign-in", handlesTaps = true) { ServiceSignIn(it) }
```

```dart
class ServiceSignIn extends StatefulWidget {
  const ServiceSignIn(this.node, {super.key});
  final Node node;

  @override
  State<ServiceSignIn> createState() => _ServiceSignInState();
}

class _ServiceSignInState extends State<ServiceSignIn> {
  String? _error;
  bool _isBusy = false;

  Future<void> _signIn() async {
    setState(() => _isBusy = true);
    String? error;
    try {
      await signIn(); // the service's library
      if (mounted) widget.node.perform();
    } on Exception {
      error = "Signing in didn't work. Please try again.";
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        FilledButton(
          onPressed: _isBusy || widget.node.isBusy ? null : _signIn,
          child: Text(widget.node.string('label') ?? 'Sign in'),
        ),
        if (_error case final error?) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ),
  );
}
..component('service-sign-in', handlesTaps: true, (context, node) => ServiceSignIn(node))
```

```ts
const serviceSignIn: Component = (node) => {
  const error = h("p", { role: "alert" });
  const button = h("button", {
    type: "button", class: "h-button h-primary",
    onclick: async () => {
      button.disabled = true;
      error.textContent = "";
      try {
        await signIn();               // the service's library
        node.perform();
      } catch {
        error.textContent = "Signing in didn't work. Please try again.";
      } finally {
        button.disabled = false;
      }
    },
  }, node.string("label") ?? "Sign in");
  return { element: h("div", {}, button, error), update: () => {} };
};
registry.component("service-sign-in", serviceSignIn, { handlesTaps: true });
```

In a browser, prefer the library's popup to its redirect. A redirect loads the page again, so nothing
is left to call `perform`.

**Signing out** is the same kind of component: it calls the library's sign-out, then
`node.perform()` for its `post="/sign-out"`. A plain `<button>` is not enough, since the library
would still have the token and sign the user straight back in.

If the library signs the user out by itself, nothing more is needed. The next request has no
token, and the answer leads to the sign-in screen.

Installed apps don't have a new component, so ship the clients before the server needs it, or put a
form that uses a cookie in its `<fallback>`. A server can accept both: check `cookies.session` first,
then `token`.
