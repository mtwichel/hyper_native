---
title: Reminders
---

A control with `remind` has the device show a notification at a certain time, without the server and without a connection. [The
protocol](protocol.md#reminders) has the rules. For anything the server has to decide later, use [push](push.md).

The parts that belong to the system, which are the question, the notification and the tap, can't be checked by this repository's tests. Try them on a phone.

## The server

```tsx
app.get("/matches/:id", ({ params, device }) => {
  const match = matches.get(params.id);
  return (
    <screen title={match.name}>
      {device.canRemind && (
        <button
          id="reminder"
          label="Remind me"
          post={`/matches/${match.id}/reminder`}
          remind={`match-${match.id}`}
          remind-at={match.start.toISOString()}
          remind-title={match.name}
          remind-message="Starts now"
          remind-open={`/matches/${match.id}`}
        />
      )}
    </screen>
  );
});

app.post("/matches/:id/reminder", ({ params, reminder }) => {
  if (reminder !== "granted") return <update target="#reminder" label="Allow notifications in the system's settings" />;
  return (
    <button id="reminder" label="Don't remind me" post={`/matches/${params.id}/no-reminder`} forget={`match-${params.id}`} />
  );
});
```

The server can't see what is set on the device, so remember it if the screen should show it. It is per device, though: someone
with two phones has the reminder on one of them. When the time changes, a control with the same `remind` sets it anew, but only
once the user uses it.

## SwiftUI

Pass `reminders: true`, and open what a tapped one has as its `path`. This is the same delegate as for [push](push.md#swiftui),
so an app with that is done:

```swift
@MainActor let hyper = HyperController()

HyperView(url: url, registry: .app, controller: hyper, reminders: true)

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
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

iOS keeps the 64 that come first, and drops the others.

## Compose

Pass `reminders = true`, and give the controller the activity's intents, as for [push](push.md#compose):

```kotlin
override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    if (savedInstanceState == null) hyper.open(intent)
    setContent { HyperView(BuildConfig.SERVER, registry, controller = hyper, reminders = true) }
}

override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    hyper.open(intent)
}
```

The activity needs `android:launchMode="singleTop"`. The library doesn't have these permissions, so that other apps don't ask for them:

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<!-- Android forgets reminders when the phone restarts. With this, they are set again. -->
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />

<application …>
    <!-- The icon in the status bar: white on transparent. Without it, it is the app's, which often shows as a gray square. -->
    <meta-data android:name="dev.hypernative.reminder_icon" android:resource="@drawable/ic_notification" />
    <!-- What the system's settings call them. Without it, "Reminders". -->
    <meta-data android:name="dev.hypernative.reminder_channel" android:resource="@string/reminders" />
</application>
```

Without the first permission, the server gets `unavailable` from Android 13 on.

A reminder can come some minutes late, more so on a phone that has lain still for long. The exact time needs a permission that
Google Play gives only to alarm clocks and calendars, so this doesn't use it. If the user stops the app by force, Android drops its reminders.

## Flutter

Pass `reminders: true`. The package has the native part for Android and iOS, which also opens what is tapped, so no controller is
needed. On other systems and in browsers `canRemind` is false.

- **Android**: the permissions and `<meta-data>` as for Compose. New apps have the `launchMode`.
- **iOS**: in `AppDelegate.swift`, import `UserNotifications`, and add this line to `didFinishLaunchingWithOptions`, unless a plugin for push already does it:

  ```swift
  UNUserNotificationCenter.current().delegate = self
  ```

## The web

A page that is closed can't show anything by itself. So `canRemind` is false, and the server gets `unavailable`. Leave the button
out, or offer a calendar file instead.
