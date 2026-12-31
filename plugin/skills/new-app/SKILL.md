---
name: new-app
description: Start a new native app with hyper_native, where one TypeScript server drives SwiftUI, Jetpack Compose, Flutter or web clients. Use when the user wants to create, scaffold or start a server-driven, hypermedia or htmx-style mobile app, or to add a hyper_native client to a project that has only some of them.
---

# Start a new app

The result is a server and one or more thin clients that run, with a passing test. Then you
replace the sample screens with the user's app.

## 1. Settle three things

Take them from the request where you can. Ask once, for only what is missing:

- **Name**, such as Trip Notes. Letters, digits and spaces.
- **App id**, such as `com.example.tripnotes`. It is hard to change after an app is in a store,
  so never invent a real company's domain. For an experiment, `com.example.…` is fine.
- **Clients**: `ios` (SwiftUI, for iPhone, iPad and Mac), `android` (Compose), `flutter` (both systems, Material look),
  `web` (any browser, phone or desktop, with no framework).
  Native clients look most at home. Flutter is one app to maintain. Start with one unless the
  user wants more, since adding another later needs no server change.

## 2. Create it

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/new-app/scripts/create.mjs" --name "Trip Notes" --id com.example.tripnotes --clients ios,android --dir ./trip-notes
```

It refuses a folder that is not empty. If it warns that a newer release is out, tell the user before you go on, and offer to
update the plugin and create the app again. It asks GitHub for the newest version, sends nothing about the user or the app, and
goes on without an answer after three seconds. Then, in the new folder:

```bash
npm install && npm test
```

Offer `git init` and a first commit if there is no repository. Don't commit without a yes. The
first builds create `pubspec.lock` and Xcode's `Package.resolved`. Commit those too: they keep the
library at the version you tested.

## 3. See it run before you change it

Follow the `run-and-debug` skill: start `npm run dev` in the background, run one client's
`run.sh`, or open `http://localhost:<port>` for the web, and look at the screen. If something fails here, it is the setup and not your code.
The first Android or Flutter build takes a few minutes.

## 4. Make it the user's app

Read the `build-feature` skill first. Then replace the sample: `store.ts` for the data,
`views.tsx` for the screens, `app.tsx` for the routes, and the tests with them. Remove what is
left of the Items sample. Set the [theme](#the-theme) in each client. For more than two or three
features, use a folder for each: "An app with many features" in the patterns of `build-feature`.

Sample data lives in memory. Ask before you add a database, sign-in or hosting: the starter has
none of them, and the server has no idea who is asking. For sign-in, use the `add-auth` skill.

## The theme

Each client has its own, in one place, for light and dark:

| | Where |
| --- | --- |
| iOS | `theme:` of `HyperView`, in `ios/App/App.swift` |
| Android | The `MaterialTheme` around `HyperView`, in `MainActivity.kt` |
| Flutter | `theme` and `darkTheme` of `MaterialApp`, in `flutter/lib/main.dart` |
| Web | `--hyper-…` variables, in `web/app.css` |

```swift
extension Theme {
  static let brand = Theme(
    accent: Color(light: .brown, dark: .orange), background: Color("Page"), row: Color("Row"),
    success: .mint, titleFont: UIFont(name: "Georgia-Bold", size: 17),
    bodyFont: UIFont(name: "Georgia", size: 17))
}

HyperView(url: url, registry: .app, theme: .brand)
```

The server can replace the colors, and only those, without a new build: `<app theme="/theme">` and a route that answers
`<theme><color name="accent" value="#7b4f2e" dark="#f0bd95" /></theme>`. "The theme" in the protocol has the rules. Build
the app's usual look into the clients all the same, since that is what a first launch shows.

Leave out what should look as the system has it. Which value colors what:

| | iOS | Android and Flutter | Web |
| --- | --- | --- | --- |
| Page | `background` | `surfaceContainerLow` | `--hyper-background` |
| Row of a list | `row` | `surfaceContainerLowest`, in dark mode `surfaceContainerHigh` | `--hyper-surface` |
| Accent | `accent` | `primary` | `--hyper-accent` |
| `tone="secondary"` | `secondary` | `onSurfaceVariant` | `--hyper-muted` |
| `tone="success"`, `warning` | `success`, `warning` | Fixed, unless the server sends them | `--hyper-success`, `--hyper-warning` |
| `tone="danger"` | `danger` | `error` | `--hyper-danger` |
| Titles of screens | `titleFont`, whose size is ignored. A Mac has its own. | `titleLarge`, and `headlineMedium` for a large one | `--hyper-font`, for all text |
| Other text | `bodyFont`, whose size is ignored. Bars and menus keep the system's, and so do filled buttons on a Mac. | The rest of the `typography` or `textTheme` | `--hyper-font` |
| Size and weight of each `style` of `text` | `text: [.title: .init(size: 28, weight: .heavy)]` | `headlineSmall` (title), `titleMedium` (headline), `bodyLarge` (body), `bodyMedium` (subheadline), `bodySmall` (caption) | `--hyper-title-size` in `rem`, `--hyper-title-weight` and so on |
| Bars, and what is on them | `bar`, `onBar` | `HyperView(theme = HyperTheme(bar = …, onBar = …))`, or `appBarTheme` and `navigationBarTheme` in Flutter | `--hyper-bar`, `--hyper-on-bar` |
| Text on the accent | `onAccent` | `onPrimary` | `--hyper-on-accent` |
| Shape of buttons | `buttonShape` | `HyperView(theme = HyperTheme(buttonShape = …))`, or `filledButtonTheme` and `outlinedButtonTheme` in Flutter | `--hyper-button-radius` |

On Android and Flutter also set `onPrimary`, `primaryContainer`, `onSurface` and the other `surface…`
colors, since bars, menus and inputs use them.

On iOS an accent color in the asset catalog works without a theme. It needs the build setting
`ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor`, which new apps have. Without that
setting `Color.accentColor` is the system's blue. In your own components use `.tint`, which is the
theme's accent: `Color.accentColor` never is.

## Add a client to an app that exists

Create a throwaway app with the same name, id and port and only the new client, in a temporary
folder. Copy its client folder over, copy the app's components into it with `add-component`, and
update `CLAUDE.md` and `README.md`.

The web client also changes the server: copy what differs in the throwaway app's `package.json`,
`server/src/main.ts` and `.gitignore`.
