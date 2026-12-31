---
title: Links that open the app
---

Every screen has a URL, so a link to your server can open that screen in the installed app: a universal link on
iOS, an app link on Android. Someone without the app gets the same address in their browser, where
[the web client](../web/README.md) or any page of yours can answer.

[The protocol](protocol.md#opening-an-address) says where the screen goes, and that someone who has to sign in
gets it after that. This guide is about the three things around it: the app's code, the app's settings, and two files
on the server. Both systems need `https`, on a domain that the phone can reach.

## The app's code

Give `HyperView` a `HyperController`, and pass it what the system gives you. It ignores links to other servers.
New apps from the plugin have this already.

```swift
@main
struct ShopApp: App {
  private let hyper = HyperController()

  var body: some Scene {
    WindowGroup {
      HyperView(url: url, registry: .app, controller: hyper)
        .onOpenURL { hyper.open($0) }
    }
  }
}
```

```kotlin
class MainActivity : ComponentActivity() {
    private val hyper = HyperController()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Someone who returns to where they were has seen it already.
        if (savedInstanceState == null) hyper.open(intent)
        setContent { HyperView(BuildConfig.SERVER, registry, controller = hyper) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        hyper.open(intent)
    }
}
```

```dart
final hyper = HyperController();

void main() {
  hyper.listenForLinks(); // before runApp, or Flutter's own navigator gets them
  runApp(const MyApp());  // with HyperView(…, controller: hyper)
}
```

A browser opens the page at the address by itself. `new HyperController()`, given to `mount` as `controller`, is for a
page that wants to open a screen from its own code.

## The app's settings

**iOS**, also with Flutter. In Xcode, select the target, then Signing & Capabilities, add Associated Domains, and
enter `applinks:shop.example.com`. This needs a paid developer account, so new apps don't have it.

**Android**, in the activity in `AndroidManifest.xml`. `singleTop` gives a link to the activity that is
already there:

```xml
<activity android:name=".MainActivity" android:exported="true" android:launchMode="singleTop">
    …
    <intent-filter android:autoVerify="true">
        <action android:name="android.intent.action.VIEW" />
        <category android:name="android.intent.category.DEFAULT" />
        <category android:name="android.intent.category.BROWSABLE" />
        <data android:scheme="https" android:host="shop.example.com" />
    </intent-filter>
</activity>
```

A new Compose app takes the host from the server's address when it is built, so there is nothing to do. In a new
Flutter app, replace `localhost`.

If a Flutter app uses a package of its own for links, such as `app_links`, turn off Flutter's own handling as that package says,
leave out `listenForLinks`, and call `hyper.open` with each link.

## The files on the server

They prove that the app and the domain have the same owner. Without them, the links open in the browser.

```ts
import type { Middleware } from "hyper-native";

const files: Record<string, unknown> = {
  "/.well-known/apple-app-site-association": {
    applinks: { details: [{ appIDs: ["ABCDE12345.com.example.shop"], components: [{ "/": "/_web/*", exclude: true }, { "/": "/*" }] }] },
  },
  "/.well-known/assetlinks.json": [{
    relation: ["delegate_permission/common.handle_all_urls"],
    target: { namespace: "android_app", package_name: "com.example.shop", sha256_cert_fingerprints: ["12:34:…"] },
  }],
};

export const appLinks: Middleware = async ({ url }, next) =>
  Object.hasOwn(files, url.pathname)
    ? { status: 200, headers: { "Content-Type": "application/json" }, body: JSON.stringify(files[url.pathname]) }
    : next();

app.use(appLinks);
```

- `ABCDE12345` is your team's id, from the membership page of your Apple developer account.
- The fingerprint is that of the key that signs the app. With Play App Signing, copy it from the Play Console, under App integrity.
  For a build of your own: `keytool -list -v -keystore ~/.android/debug.keystore -storepass android`. List both to test both.
- Use `exclude` for whatever is not a screen. Android has no such list before version 15.
- Both must answer with 200 and no redirect, to anyone.

## Try it

Links to `localhost` can't be verified, but Android lets you send one straight to the app:

```bash
adb shell am start -a android.intent.action.VIEW -d "http://localhost:4100/orders" com.example.shop
```

On a hosted server, `adb shell pm get-app-links com.example.shop` says whether the domain is `verified`. On an iOS simulator:

```bash
xcrun simctl openurl booted https://shop.example.com/orders
```

Try each link with the app closed, with it open on another tab, and signed out. On a phone, tap the link in a message
or note: one typed into the browser's address bar stays in the browser. iOS fetches the file through Apple's servers when the app is
installed, which can take a day to notice a change. While developing, use `applinks:shop.example.com?mode=developer`, and turn on
Associated Domains Development in the phone's developer settings.
