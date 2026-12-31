# hyper-native for Claude Code

Skills for building apps with [hyper_native](https://github.com/mtwichel/hyper_native).

```
/plugin marketplace add mtwichel/hyper_native
/plugin install hyper-native@hyper-native
```

| Skill | What it does |
| --- | --- |
| `new-app` | Creates a server and the SwiftUI, Compose, Flutter or web clients you choose, ready to run. |
| `build-feature` | The protocol and its patterns, for screens, forms, lists and navigation. |
| `add-component` | Adds a native component to the server's types and to every client. |
| `add-auth` | Adds sign-in, with a session cookie, Firebase, Supabase or another service. |
| `upgrade` | Moves the server and every client to a newer version, and finds what that changes in the app. |
| `run-and-debug` | Runs the apps and reads the inspector to check work and find mistakes. |

Claude picks them by itself. You can also ask for one: `/hyper-native:new-app`.

It needs Node 22 or later, which is all the web client takes, and the tools of the other clients you choose: Xcode, the Android SDK, or
Flutter 3.47 or later.
