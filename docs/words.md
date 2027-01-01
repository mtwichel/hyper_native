---
title: The client's own words
---

Nearly all text comes from your server, in the user's language. The client says a few things by itself, such as that the server
can't be reached, which your server can't know about. These are in English until your app gives its own.

Give the words beside the theme. Leave out what may stay in English.

```swift
HyperView(url: url, registry: .app, words: Words {
  $0.unreachable = String(localized: "Can't reach the server. Check your connection and try again.")
  $0.retry = String(localized: "Try again")
  $0.remove = { String(localized: "Remove \($0)") }
})
```

```kotlin
val resources = LocalContext.current.resources
HyperView(
    url, registry,
    words = HyperWords(
        unreachable = stringResource(R.string.unreachable),
        retry = stringResource(R.string.retry),
        remove = { resources.getString(R.string.remove, it) },
    ),
)
```

```dart
final l10n = AppLocalizations.of(context)!;
HyperView(
  url: url,
  registry: registry,
  words: HyperWords(unreachable: l10n.unreachable, retry: l10n.retry, remove: l10n.remove),
);
```

```ts
const german = { unreachable: "Der Server ist nicht erreichbar.", retry: "Erneut versuchen", remove: (name: string) => `${name} entfernen` };
mount(document.body, { registry, words: navigator.language.startsWith("de") ? german : {} });
```

- What the server sends comes first: a `label`, a `placeholder` or a `confirm-label` of yours is used instead of the client's word.
- The server picks the language from what the device prefers, and your app picks the words. Support the same languages in both.
- When the words change while the app runs, the next message and the next drawing have the new ones. On the web, pass a function
  that returns the words if they can change.
- A component of your own can use them too, as `node.words`.
- What the system itself shows, such as a date picker, the keyboard or a question for permission, is in the system's language. An
  iPhone app has to list its languages in Xcode for that.

## Messages

| Name | In English | Client |
|---|---|---|
| `unreachable` | Can't reach the server. Check your connection and try again. | all |
| `somethingWrong` | Something went wrong. Please try again. | all |
| `uploadFailed` | The file could not be uploaded. Please try again. | all |
| `tooLarge` | That is too large to send. | all |
| `fileTooLarge(size)` | That file is too large. Choose one of at most 2.5 MB. | all |
| `bytes(count)` | 512 bytes | all |
| `fileNotOpened` | That file could not be opened. Please try again. | SwiftUI, Compose, Flutter |
| `showingOld(time)` | Can't reach the server. Showing what was here at 14:05. | all |
| `loadFailed` | Couldn't load this | all |
| `signInNotOpened` | Couldn't open the page to sign in. | all |
| `signInFailed` | Signing in didn't work. Please try again. | all |
| `noApp` | No app on this device can open this. | SwiftUI, Compose, Flutter |
| `maybeNoApp` | If nothing opened, no app on this device can open this. | Flutter, web |
| `tabBlocked` | The browser blocked a new tab. | Flutter, web |
| `copied` | Copied | all |
| `notCopied` | Couldn't copy this. | Flutter, web |

- `bytes` is the size in `fileTooLarge` when that is less than 1 KB. `KB` and `MB` are the same in every language.
- `maybeNoApp` is for a browser, which doesn't say whether an app has opened.

## Buttons

| Name | In English | Client |
|---|---|---|
| `retry` | Try again | all |
| `ok` | OK | all |
| `cancel` | Cancel | all |
| `done` | Done | SwiftUI, web |
| `back` | Back | SwiftUI, Compose, web |
| `close` | Close | SwiftUI, Compose, web |
| `discard` | Discard | all |
| `more` | More | Compose, Flutter, web |
| `open` | Open | Flutter, web |
| `reload` | Reload | SwiftUI |
| `choose` | Choose | all |
| `clear(label)` | Clear Date | SwiftUI, Compose, Flutter |
| `clearSearch` | Clear search | Compose, Flutter |
| `photoLibrary` | Photo library | SwiftUI, Compose, Flutter |
| `files` | Files | SwiftUI, Compose, Flutter |
| `chooseFile` | Choose a file | all |
| `removeFile` | Remove file | all |
| `search` | Search | all |
| `add` | Add | all |
| `addValue(text)` | Add “oat milk” | all |
| `remove(label)` | Remove Oat milk | all |

## Read aloud

A screen reader says these, or they are the hint of a button that only has an icon.

| Name | In English | Client |
|---|---|---|
| `selected` | Selected | all |
| `expanded` | Expanded | SwiftUI |
| `collapsed` | Collapsed | SwiftUI |
| `loading` | Loading | web |
| `progress` | Progress | web |
| `sending` | Sending | SwiftUI, Flutter, web |
| `image` | Image | all |
| `openFullScreen` | Opens full screen / Open full screen / open full screen | SwiftUI, Compose, Flutter |
| `play` | Play | SwiftUI, Compose, Flutter |
| `pause` | Pause | Compose, Flutter |
| `position` | Position | Compose |
| `showControls` | Show controls | Compose, Flutter |
| `hideControls` | Hide controls | Compose, Flutter |
| `soundOn` | Turn sound on | Compose, Flutter |
| `soundOff` | Turn sound off | Compose, Flutter |
| `fullScreen` | Full screen | Compose, Flutter |
| `leaveFullScreen` | Leave full screen | Compose, Flutter |
| `decrease(label)` | Decrease Cups | Compose, Flutter, web |
| `increase(label)` | Increase Cups | Compose, Flutter, web |
| `timeLeft` | Time left | all |
| `duration(hours, minutes, seconds)` | 1 minute 30 seconds | all |
| `suggestions(count)` | 3 suggestions | all |
| `qrCode` | QR code | all |
| `barcode` | Barcode | all |
| `map` | Map | all |
| `pin` | Pin | all |

- `openFullScreen` ends a sentence of Android's, such as "Double tap to open full screen". VoiceOver reads it on its own.
- `duration` is what a `countdown` still takes. With hours, the seconds are 0. Leave out what is 0.
