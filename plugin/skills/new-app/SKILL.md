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
- **Clients**: `ios` (SwiftUI), `android` (Compose), `flutter` (both systems, Material look),
  `web` (any browser, phone or desktop, with no framework).
  Native clients look most at home. Flutter is one app to maintain. Start with one unless the
  user wants more, since adding another later needs no server change.

## 2. Create it

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/new-app/scripts/create.mjs" --name "Trip Notes" --id com.example.tripnotes --clients ios,android --dir ./trip-notes
```

It refuses a folder that is not empty. Then, in the new folder:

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
left of the Items sample. Set the theme in each client. For more than two or three features, use a
folder for each: "An app with many features" in the patterns of `build-feature`.

Sample data lives in memory. Ask before you add a database, sign-in or hosting: the starter has
none of them, and the server has no idea who is asking. For sign-in, use the `add-auth` skill.

## Add a client to an app that exists

Create a throwaway app with the same name, id and port and only the new client, in a temporary
folder. Copy its client folder over, copy the app's components into it with `add-component`, and
update `CLAUDE.md` and `README.md`.

The web client also changes the server: copy what differs in the throwaway app's `package.json`,
`server/src/main.ts` and `.gitignore`.
