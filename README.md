# hyper_native

[htmx](https://htmx.org)'s model for native apps. A server answers requests with markup, and
a thin client draws it with real native components: SwiftUI, Jetpack Compose and Flutter,
or plain HTML elements on the web. You register your own components, and the server uses them by
name. "hyper_native" is a working name.

**[Read the documentation](https://mtwichel.github.io/hyper_native/)**, with [every built-in component](https://mtwichel.github.io/hyper_native/components/) drawn live.

```xml
<screen title="Menu" title-display="large">
  <toolbar>
    <button placement="primary" icon="bag" label="Bag" get="/bag" open="sheet"/>
  </toolbar>
  <list>
    <drink-card name="Latte" price="$4.50" get="/menu/latte" open="push"/>
  </list>
</screen>
```

```swift
registry.component("drink-card") { node in
  DrinkCard(name: node.string("name") ?? "", price: node.string("price") ?? "")
}
```

```kotlin
component("drink-card") { node ->
    DrinkCard(name = node.string("name").orEmpty(), price = node.string("price").orEmpty())
}
```

```dart
registry.component(
  'drink-card',
  (context, node) => DrinkCard(name: node.string('name') ?? '', price: node.string('price') ?? ''),
);
```

```ts
registry.component("drink-card", (node) =>
  h("div", { class: "drink-card" }, node.string("name"), node.string("price")));
```

## Make an app with it

With [Claude Code](https://claude.com/claude-code), install the plugin and say what you want:

```
/plugin marketplace add mtwichel/hyper_native
/plugin install hyper-native@hyper-native
```

> Start a new app for planning trips, for iPhone and Android.

It creates a server and the clients you choose from [templates](plugin/skills/new-app/template),
and knows how to build screens, add native components, and check its work in the real apps. The
plugin comes from the latest release, not from `main`. The same without Claude:

```bash
git clone --depth 1 --branch v0.3.0 https://github.com/mtwichel/hyper_native.git
node hyper_native/plugin/skills/new-app/scripts/create.mjs --name "Trip Notes" --id com.example.tripnotes --clients ios,android,flutter
```

From 0.2.0, `web` is a client too.

To move an app to a newer version, ask Claude to upgrade it, or follow the [changelog](CHANGELOG.md).

To add a package to a project you have, take the version from the latest
[release](https://github.com/mtwichel/hyper_native/releases). None is on a registry yet.

| | |
| --- | --- |
| Server | `npm install https://github.com/mtwichel/hyper_native/releases/download/v0.3.0/hyper-native-0.3.0.tgz` |
| SwiftUI | Add the package `https://github.com/mtwichel/hyper_native`, product `HyperNative` |
| Compose | `io.github.mtwichel:hyper-native:0.3.0`, from the Maven repository `https://raw.githubusercontent.com/mtwichel/hyper_native/maven` |
| Flutter | `git: { url: https://github.com/mtwichel/hyper_native.git, path: flutter, ref: v0.3.0 }` |
| Web, from 0.2.0 | `npm install https://github.com/mtwichel/hyper_native/releases/download/v0.3.0/hyper-native-web-0.3.0.tgz` |

## What is here

| Folder | What it is |
| --- | --- |
| `docs/` | [The documentation](https://mtwichel.github.io/hyper_native/): [the protocol](https://mtwichel.github.io/hyper_native/protocol/), and why it is the way it is, every component, and guides to [signing in](https://mtwichel.github.io/hyper_native/auth/), [links](https://mtwichel.github.io/hyper_native/links/) and [push notifications](https://mtwichel.github.io/hyper_native/push/) and [analytics](https://mtwichel.github.io/hyper_native/events/). |
| `server/` | A small TypeScript server library with type-checked JSX. Any language that can write XML would do. |
| `swift/` | The SwiftUI client. It never mentions coffee. iOS 18 and macOS 15 or later, no dependencies. |
| `android/` | The Jetpack Compose client, with the same rules and the same tests. Android 8 and later. |
| `flutter/` | The Flutter client, with Material widgets on both iOS and Android, and the same tests again. |
| [`web/`](web/README.md) | The web client, for phones and desktops: plain TypeScript, no framework, no dependencies, and the same tests. |
| `map/` | [A map with pins](https://mtwichel.github.io/hyper_native/map/), a package of its own for each client, so that only apps with a map carry one. |
| `plugin/` | The Claude Code plugin, with the templates for new apps. |
| `examples/coffee/` | A coffee shop: one server, and an iPhone, iPad and Mac app, an Android, a Flutter and a web app that are each only a URL and four components. |

## Your own components

Register a native view, and the server can use it by name. `HyperPreview` draws it from a piece of markup without a server, in an
Xcode or Compose preview, and in a test that taps it and reads what would have been sent.
[How that works](https://mtwichel.github.io/hyper_native/own-components/).

## Looks

Each client takes its colors and fonts from one place: a `Theme` in SwiftUI, a `MaterialTheme` in
Compose and Flutter, and CSS variables on the web.

```swift
HyperView(url: url, registry: .app, theme: Theme(accent: .brown, background: Color(light: .white, dark: .black)))
```

The server can change the colors later, without a new build: `<app theme="/theme">` names a `<theme>`, which the app
saves and puts over its own. [How that works](https://mtwichel.github.io/hyper_native/looks/#colors-from-the-server).

```tsx
app.get("/theme", () => reply(<theme><color name="accent" value="#7b4f2e" dark="#f0bd95" /></theme>, { cache: { staleIfError: 604800 } }));
```

[Which value colors what](https://mtwichel.github.io/hyper_native/looks/#which-value-colors-what), such as `surfaceContainerLow` for
the page on Android.

The client says a few things by itself, such as that it can't reach the server. Those are English until your app
[gives its own words](https://mtwichel.github.io/hyper_native/words/).

## Opening at once, and offline

Give a screen `cache` times in its `reply`, and the app keeps a copy on the device: the screen opens
at once, and works with no connection. [How that works](https://mtwichel.github.io/hyper_native/protocol/#the-on-device-cache).

## Signing in

Every client keeps cookies as a browser does, so a session cookie from your server just works. For
a service such as Firebase or Supabase, whose own library signs the user in, give `HyperView` a
function that returns the current token, and each request carries it:

```swift
HyperView(url: url, registry: .app, token: { isRejected in try await currentToken(refresh: isRejected) })
```

On the server, `auth` closes every route that isn't in `app.public`:

```tsx
const app = new HyperServer<User>({
  auth: {
    user: ({ cookies, token }) => findUser(cookies.session, token),
    signedOut: () => <app href="/sign-in" />,
  },
});
```

The libraries know nothing about any one service. [The guides](https://mtwichel.github.io/hyper_native/auth/) cover
[your own accounts](https://mtwichel.github.io/hyper_native/auth/cookies/), [Firebase](https://mtwichel.github.io/hyper_native/auth/firebase/),
[Supabase](https://mtwichel.github.io/hyper_native/auth/supabase/) and [other services](https://mtwichel.github.io/hyper_native/auth/tokens/). The plugin's `add-auth`
skill follows the same ones. The rules are in [the protocol](https://mtwichel.github.io/hyper_native/protocol/#signing-in).

## Taking payments

Register a component that opens a payment service's own sheet, so cards never reach your server.
[The guide](https://mtwichel.github.io/hyper_native/payments/) does it with Stripe, Apple Pay and Google Pay, and says when the
app stores want their own payments instead. [Its example](examples/payments) has a server and an iPhone app.

## Run the example

Needs Node 22 or later. The iOS app needs Xcode 26 or later, and the Android app needs JDK 21
and the Android SDK (from Android Studio or Homebrew, or set `ANDROID_HOME`). The Flutter app needs Flutter 3.47 or later, and
`.fvmrc` picks one for [FVM](https://fvm.app). Tested with Node 23, Flutter 3.50.4,
Xcode 27.3, iOS 27.3 and an Android 17 emulator.

```bash
npm install
npm run coffee
```

The web app is now at http://localhost:4100. For the others, in another terminal, any of:

```bash
./examples/coffee/ios/run.sh
```

```bash
./examples/coffee/ios/run.sh --mac
```

```bash
./examples/coffee/android/run.sh
```

```bash
./examples/coffee/flutter/run.sh
```

The Android script needs a running emulator or a connected phone, and the Flutter script
either that or a running simulator. You can also open
`examples/coffee/ios/Coffee.xcodeproj` in Xcode, or `android/` in Android Studio. Edit
`examples/coffee/server/src/views.tsx` and pull to refresh, or reload the page: the app changes without a rebuild.
The shop's data is in memory, so it resets when the server restarts.

### See the requests

`npm run coffee` also serves http://localhost:4100/_inspect, which shows each request and
response live: headers, form values and markup, from every app at once. It is middleware, so
any server built on the library can have it:

```ts
import { inspector } from "hyper-native/inspector";

app.use(inspector());
```

It shows everything users send, passwords included, and has no sign-in. Leave it out in
production, as `npm start` does. `app.use` takes your own middleware too: a function that gets
the request and `next`, and returns a response.

### Serve the web app

The server gives a browser the page, and the page asks the same address for the screen:

```ts
import { web } from "hyper-native/web";

app.use(web({ folder: new URL("../../web/dist", import.meta.url) }));
```

After changing the web app's own code, run `npm --workspace coffee-web run build`. What a browser adds, such as
links and the back button, is in [the protocol](https://mtwichel.github.io/hyper_native/protocol/#in-a-browser).

### Host it

A host such as [Railway](https://railway.com) can run the server and the web app with `npm start`. It has no accounts:
everyone who can reach it shares one bag. Put its address in `examples/coffee/railway-url`, and
give any of the three scripts `--railway` first to use it instead of localhost:

```bash
./examples/coffee/ios/run.sh --railway
```

## Test

```bash
npm test & swift test & (cd android && ./gradlew testDebugUnitTest) & (cd flutter && flutter test) & (cd map/flutter && flutter test) & wait
```

`swift test` runs the views as a Mac app has them. This runs them as iOS does, on the Mac and without a simulator:

```bash
xcodebuild test -scheme HyperNative-Package -destination 'platform=macOS,variant=Mac Catalyst'
```

## Change the documentation

It is a [Starlight](https://starlight.astro.build) site in `docs/`, and every push to `main` publishes it. It needs Node 22.23 or later:

```bash
cd docs && npm install && npm run dev
```

`npm run build` and then `node scripts/check-links.mjs` in the root find links that lead nowhere. The plugin has copies of
the protocol and the guides to signing in: `npm run check` says when they differ. It also names every component and icon that
the server or a client has, and another client lacks.

## Release

```bash
./scripts/release.sh 0.2.0
```

First rename "Unreleased" in the [changelog](CHANGELOG.md) to the version. The script stops without it, since the plugin's
`upgrade` skill reads there what may break, and what to do about it.

This builds and tests every package, and creates apps with the plugin that install them and run their own tests. Add
`--publish` to also tag it, push it and create the GitHub release. The plugin that people install changes only with a
release. To try the one in your checkout, run `claude --plugin-dir ./plugin`. Until 1.0, a new minor version may break apps.

## License

[MIT](LICENSE)
