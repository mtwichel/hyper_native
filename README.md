# hyper_native

[htmx](https://htmx.org)'s model for native apps. A server answers requests with markup, and
a thin client draws it with real native components: SwiftUI, Jetpack Compose and Flutter today,
with the web to follow. You register your own components, and the server uses them by
name. "hyper_native" is a working name.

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

| Folder | What it is |
| --- | --- |
| [`docs/protocol.md`](docs/protocol.md) | The protocol, and why it is the way it is. Start here. |
| `server/` | A small TypeScript server library with type-checked JSX. Any language that can write XML would do. |
| `swift/` | The SwiftUI client. It never mentions coffee. iOS 18 and later, no dependencies. |
| `android/` | The Jetpack Compose client, with the same rules and the same tests. Android 8 and later. |
| `flutter/` | The Flutter client, with Material widgets on both iOS and Android, and the same tests again. |
| `examples/coffee/` | A coffee shop: one server, and an iOS, an Android and a Flutter app that are each only a URL and four components. |

## Run

Needs Node 22 or later. The iOS app needs Xcode 26 or later, and the Android app needs JDK 21
and the Android SDK (set `ANDROID_HOME`). The Flutter app needs Flutter 3.47 or later, and
`.fvmrc` picks one for [FVM](https://fvm.app). Tested with Node 23, Flutter 3.50.4,
Xcode 27.3, iOS 27.3 and an Android 17 emulator.

```bash
npm install
npm run coffee
```

In another terminal, any of:

```bash
./examples/coffee/ios/run.sh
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
`examples/coffee/server/src/views.tsx` and pull to refresh: the app changes without a rebuild.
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

### Host it

A host such as [Railway](https://railway.com) can run the server with `npm start`. It has no accounts:
everyone who can reach it shares one bag. Put its address in `examples/coffee/railway-url`, and
give any of the three scripts `--railway` first to use it instead of localhost:

```bash
./examples/coffee/ios/run.sh --railway
```

## Test

```bash
npm test & (cd swift && swift test) & (cd android && ./gradlew :hyper:testDebugUnitTest) & (cd flutter && flutter test) & wait
```
