---
title: Location
---

A control with `ask="location"` sends where the user is to your server. [The protocol](protocol.md#where-the-user-is) has the
rules. Each app has to say in its own settings that it wants to know, and why.

## The server

```tsx
app.get("/shops", () => (
  <screen title="Shops">
    <column id="shops" padding={16}>
      <button label="Shops near me" get="/shops/near" ask="location" target="#shops" />
    </column>
  </screen>
));

app.get("/shops/near", ({ location }) => {
  // Refused, impossible, or an app from before this.
  if (location?.permission !== "granted") return <column id="shops" padding={16}>{/* a field for the city */}</column>;
  const { latitude, longitude, accuracy } = location;
  return <column id="shops" padding={16}>{/* the closest ones */}</column>;
});
```

Ask when the reason is clear from the screen, since a system asks only once or twice. After that the answer is
`denied` at once, and only the system's settings can change it. Say so in your answer.

Use `ask="precise-location"` only for what needs it, such as a delivery to where the user stands. A user can still allow only the
approximate place, so look at `accuracy`.

Where someone is is personal. The clients and the server log and keep nothing of it, so don't either: put it in no address, no
log and no redirect, and in your database only if the user expects that.

## iOS

In `Info.plist`, `NSLocationWhenInUseUsageDescription` is the reason that the system's question shows. Without it, the server gets `unavailable`.

To have the system offer only the approximate place, add `NSLocationDefaultAccuracyReduced` with `true`. If you also use
`precise-location`, add the reason for that one, for a user who allowed only the approximate place:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Shows the shops around you.</string>
<key>NSLocationDefaultAccuracyReduced</key>
<true/>
<key>NSLocationTemporaryUsageDescriptionDictionary</key>
<dict>
  <key>precise-location</key>
  <string>Brings the order to where you are.</string>
</dict>
```

Also name it in your privacy manifest and in the App Store's questions about privacy.

## macOS

The same `NSLocationWhenInUseUsageDescription`. An app in the sandbox also needs the entitlement
`com.apple.security.personal-information.location`.

## Android

In the app's manifest. The library doesn't have them, so that an app without this doesn't ask for them:

```xml
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<!-- Only for precise-location. -->
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
```

Without the first one, the server gets `unavailable`. Name it in Google Play's form about data safety.

## Browsers

Nothing to set, but the page needs `https`, or `localhost`. In a frame of another site, that one has to allow it with `allow="geolocation"`. A
`Permissions-Policy` header must not forbid it.

## Flutter

The package has the native part for Android and iOS, so set what is above for each. In a browser it works as well. On macOS, Windows and
Linux the server gets `unavailable`.
