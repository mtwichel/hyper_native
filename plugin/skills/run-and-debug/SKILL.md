---
name: run-and-debug
description: Run a hyper_native app, check work in the real clients, and find out why a tap, swap, form, sheet or screen does not behave. Use after changing a hyper_native app's server or clients, or when something is wrong or missing on screen.
---

# Run and debug

Two sources tell you everything: what is on the screen, and what went over the network.

## Run

1. Server: `npm run dev`, in the background. It restarts when a file changes, and its in-memory
   data starts over. If the port is taken, it may already be running: check before you start
   another, and never stop one you didn't start. It first says which version of hyper_native each part uses, and warns if
   they differ.
2. Client: `./ios/run.sh ["iPhone 17"]`, or `./ios/run.sh --mac` for the Mac app, `./android/run.sh` (needs a running emulator or phone) or
   `./flutter/run.sh -d <device>`, which keeps running, so put it in the background.
   The web client needs only the server: open `http://localhost:<port>`, at phone and desktop size.
3. After a server change, pull to refresh, reopen the app or reload the page. Rebuild only for a new component.

To only check that they build:

```bash
(cd ios && xcodebuild -scheme "$(basename *.xcodeproj .xcodeproj)" -destination 'generic/platform=iOS Simulator' -quiet build)
```

```bash
(cd android && ./gradlew :app:assembleDebug)
```

```bash
(cd flutter && flutter analyze && flutter build apk --debug)
```

```bash
npm run check && node web/build.mjs
```

"SDK location not found" means that Gradle needs `ANDROID_HOME`: `~/Library/Android/sdk` on a Mac or
`~/Android/Sdk` on Linux with Android Studio, or `/opt/homebrew/share/android-commandlinetools` with
Homebrew. The `run.sh` scripts find it by themselves.

Look at the app with whatever this session has: a simulator, browser or Maestro tool, or

```bash
xcrun simctl io booted screenshot screen.png
adb exec-out screencap -p > screen.png
```

## See the requests

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/run-and-debug/scripts/inspect.mjs"
```

This lists the latest requests from every app. `--id 12` shows one in full: headers, form values
and markup, both ways. `--path /bag` filters, `--last 50` lists more, and `--url` is for another
port. The user can watch the same thing live at `/_inspect`.

Try a route without any app:

```bash
curl -i -X POST localhost:4100/items -d 'title=Hello'
```

## Find the cause

| What you see | Look at |
| --- | --- |
| A tap sends no request | The control's `trigger`, a `<form>` id that `submit` doesn't match, or a component with `handlesTaps` that never calls `perform` |
| The request is right, but nothing changes | The response has no element for the `target`, or the id is not on that screen. The client logs "No target" |
| It works once, then never again | The replacement lacks the `id` |
| A new screen opens instead of a swap | `target` is missing. A `get` without one pushes |
| "Something went wrong" | A status of 400 or more without markup, or a wrong `Content-Type`. The server's log has the error |
| "Can't reach the server" | The server is not running, or on Android `adb reverse` is gone since the emulator restarted. Run `run.sh` again |
| Another screen shows old data | It is in no `groups`, or the change doesn't `invalidates` them |
| The sheet stays open after saving | The reply lacks `close: "sheet"`, or its status is an error |
| "Unknown component" | That client's registry. Use the `add-component` skill |
| The browser shows a 404, or an old version | `web/dist` is missing or old. Run `node web/build.mjs` |
| The app uses an old address | The server URL is built in. Run `run.sh` again |

Client logs: the browser's console, `adb logcat -d | grep HyperNative` or
`xcrun simctl spawn booted log show --last 2m --predicate 'subsystem == "HyperNative"'`.

Fix the cause on the server when you can: every installed app gets it at once. When you are
done, say which clients you really looked at, and which you did not.
