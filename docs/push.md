---
title: Push notifications
---

The server decides when to ask, gets a token for each device, and sends to it through a push service. The app has one
function for the part that needs a library, so any service works. [The protocol](protocol.md#notifications) has the rules.
This guide sets up one service completely: Firebase Cloud Messaging, which reaches iOS, Android and browsers.

The code below was written against Firebase's documentation. It is not part of this repository's tests, and a
notification only really arrives on a phone.

## The server

Name the path that takes the tokens in the shell, for people who are signed in, and offer a button wherever it makes sense:

```tsx
app.get("/", () => <app push="/devices">{/* tabs */}</app>);

app.get("/settings", ({ device }) => (
  <screen title="Settings">
    <list>
      {device.canPush && <button id="notifications" label="Turn on notifications" ask="push" />}
      <button label="Sign out" post="/sign-out" />
    </list>
  </screen>
));

/** Tokens, and whose they are. Keep them in your database. */
const devices = new Map<string, string>();

app.post("/devices", ({ form, user }) => {
  const token = form.get("token");
  const isGranted = form.get("permission") === "granted";
  if (token && isGranted) devices.set(token, user.id);
  else if (token) devices.delete(token);
  // Only an app that has just asked shows this.
  const label = isGranted ? "Notifications are on" : "Allow notifications in the system's settings";
  return <update target="#notifications" label={label} />;
});

app.post("/sign-out", ({ device }) => {
  if (device.pushToken) devices.delete(device.pushToken);
  return reply(<app href="/sign-in" />, { cookies: { session: null } });
});
```

A token belongs to one user at a time, so store it as the key. To ask after something the user did, such as an order,
answer with `reply(…, { ask: "push" })`.

To send, install `firebase-admin`, and give it a service account as
[its guide](https://firebase.google.com/docs/admin/setup) says. `path` is the screen to open:

```ts
import { applicationDefault, initializeApp } from "firebase-admin/app";
import { getMessaging } from "firebase-admin/messaging";

initializeApp({ credential: applicationDefault() });

export async function notify(userId: string, message: { title: string; body: string; path: string }) {
  const { title, body, path } = message;
  const tokens = [...devices].filter(([, owner]) => owner === userId).map(([token]) => token);
  if (!tokens.length) return;
  const { responses } = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: { path },
    webpush: { fcmOptions: { link: new URL(path, "https://shop.example.com").href } },
  });
  // Such as when someone deleted the app.
  for (const [index, { error }] of responses.entries()) {
    if (error?.code === "messaging/registration-token-not-registered") devices.delete(tokens[index]);
  }
}
```

## SwiftUI

This is for iPhone and iPad. A Mac app needs an `NSApplicationDelegate` instead, which hasn't been tried.

Add the package `https://github.com/firebase/firebase-ios-sdk` with the product `FirebaseMessaging`, and
`GoogleService-Info.plist` to the target. Under Signing & Capabilities add Push Notifications, which needs a paid developer
account. Upload an APNs key in the Firebase console, under Cloud Messaging.

```swift
import FirebaseCore
import FirebaseMessaging
import HyperNative
import SwiftUI
import UserNotifications

@MainActor let hyper = HyperController()

@main
struct ShopApp: App {
  @UIApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    WindowGroup {
      HyperView(url: url, registry: .app, push: pushToken, controller: hyper)
        .onOpenURL { hyper.open($0) }
    }
  }
}

@MainActor func pushToken(mayAsk: Bool) async throws -> String? {
  let center = UNUserNotificationCenter.current()
  if mayAsk { _ = try await center.requestAuthorization(options: [.alert, .badge, .sound]) }
  guard await center.notificationSettings().authorizationStatus == .authorized else { return nil }
  return try await Messaging.messaging().token()
}

final class AppDelegate: NSObject, UIApplicationDelegate, MessagingDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    FirebaseApp.configure()
    Messaging.messaging().delegate = self
    UNUserNotificationCenter.current().delegate = self
    // This asks the user nothing.
    application.registerForRemoteNotifications()
    return true
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    Messaging.messaging().apnsToken = token
  }

  nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
    Task { @MainActor in hyper.pushTokenChanged() }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard let path = response.notification.request.content.userInfo["path"] as? String else { return }
    await hyper.open(path)
  }

  /// Also shows them while the app is open.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
```

## Compose

Follow [Firebase's setup](https://firebase.google.com/docs/android/setup) for the Gradle plugin and `google-services.json`. Add
`firebase-messaging`, and `kotlinx-coroutines-play-services` for `await()`. In the manifest:

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<application …>
    <service android:name=".MessagingService" android:exported="false">
        <intent-filter><action android:name="com.google.firebase.MESSAGING_EVENT" /></intent-filter>
    </service>
</application>
```

```kotlin
val hyper = HyperController()

class MainActivity : ComponentActivity() {
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { answer?.complete(it) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Firebase puts the path in the intent, where this finds it.
        if (savedInstanceState == null) hyper.open(intent)
        setContent { HyperView(BuildConfig.SERVER, registry, controller = hyper, push = ::pushToken) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        hyper.open(intent)
    }

    private suspend fun pushToken(mayAsk: Boolean): String? {
        val notifications = NotificationManagerCompat.from(this)
        // Before Android 13 there is nothing to ask.
        if (mayAsk && !notifications.areNotificationsEnabled() && Build.VERSION.SDK_INT >= 33) {
            val asked = CompletableDeferred<Boolean>().also { answer = it }
            permission.launch(Manifest.permission.POST_NOTIFICATIONS)
            asked.await()
        }
        return if (notifications.areNotificationsEnabled()) FirebaseMessaging.getInstance().token.await() else null
    }

    private companion object {
        /** Not in the activity, since the phone may be turned while the question is there. */
        var answer: CompletableDeferred<Boolean>? = null
    }
}

class MessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        Handler(Looper.getMainLooper()).post { hyper.pushTokenChanged() }
    }
}
```

The activity needs `android:launchMode="singleTop"`, which new apps have. Android shows the notification only while the app
is in the background. To show it in the foreground too, post one from `onMessageReceived`, with an intent for
`MainActivity` that has the `path` as an extra.

## Flutter

Add `firebase_core` and `firebase_messaging`, and run `flutterfire configure`. iOS also needs what it needs above:
the Push Notifications capability, and the APNs key.

```dart
final hyper = HyperController();

Future<void> main() async {
  hyper.listenForLinks();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  void open(RemoteMessage message) {
    if (message.data['path'] case final String path) hyper.open(path);
  }

  FirebaseMessaging.onMessageOpenedApp.listen(open);
  FirebaseMessaging.instance.onTokenRefresh.listen((_) => hyper.pushTokenChanged());
  // The one that started the app.
  if (await FirebaseMessaging.instance.getInitialMessage() case final message?) open(message);
  runApp(const MyApp()); // with HyperView(…, controller: hyper, push: pushToken)
}

Future<String?> pushToken(bool mayAsk) async {
  final messaging = FirebaseMessaging.instance;
  final settings = mayAsk ? await messaging.requestPermission() : await messaging.getNotificationSettings();
  return settings.authorizationStatus == AuthorizationStatus.authorized ? await messaging.getToken() : null;
}
```

## The web

Add `firebase`, and create a Web Push certificate in the console, under Cloud Messaging. Its public key is the `vapidKey`.
A browser receives messages in a service worker, which is a script of its own. Serve these two lines, bundled, as `/_web/push.js`:

```ts
// push.ts
import { initializeApp } from "firebase/app";
import { getMessaging } from "firebase/messaging/sw";
getMessaging(initializeApp(firebaseConfig));
```

```ts
const messaging = getMessaging(initializeApp(firebaseConfig)); // from "firebase/messaging"

mount(host, {
  registry,
  push: async (mayAsk) => {
    if (!("Notification" in window)) return;
    const permission = mayAsk ? await Notification.requestPermission() : Notification.permission;
    if (permission !== "granted") return;
    const serviceWorkerRegistration = await navigator.serviceWorker.register("/_web/push.js");
    return getToken(messaging, { vapidKey, serviceWorkerRegistration });
  },
});
```

A tap opens the `link` that the server sent, which is the screen's own address. Browsers let a page ask only
right after a tap, so use a button here: `reply(…, { ask: "push" })` may come too late. On an iPhone, only a page that was added to the home screen can
ask at all.

## Try it

Real delivery needs a phone, or an Android emulator with Google Play. Print the token in `/devices`, and send to it
from the Firebase console, with `path` under Custom data. Try a tap with the app closed, open, and signed out.

An iOS simulator can show one without any service, which tests the tap:

```bash
echo '{ "aps": { "alert": "Your order is ready" }, "path": "/orders/7" }' | xcrun simctl push booted com.example.shop -
```

On Android this does the same as a tap:

```bash
adb shell am start -n com.example.shop/.MainActivity --es path /orders/7
```

## Another service

Return that service's token from `push`, call `pushTokenChanged()` when it has a new one, and pass the `path` of a tapped
notification to `open`. With APNs alone, for example, the token is what `didRegisterForRemoteNotificationsWithDeviceToken`
gives. A web app can also return a whole `PushSubscription` as JSON.
