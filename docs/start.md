---
title: Get started
description: Make a new app with hyper_native, or add it to one you have.
---

A hyper_native app is a server and one or more thin clients. The server answers requests with markup, and each client
draws it with the components of its platform. [The protocol](protocol.md) says how, and why it is that way.

## Make a new app

With [Claude Code](https://claude.com/claude-code), install the plugin and say what you want:

```
/plugin marketplace add mtwichel/hyper_native
/plugin install hyper-native@hyper-native
```

> Start a new app for planning trips, for iPhone and Android.

The plugin creates a server and the clients you choose, and knows how to build screens, add native components, and check
its work in the real apps. The same without Claude:

```bash
git clone --depth 1 --branch v0.3.0 https://github.com/mtwichel/hyper_native.git
node hyper_native/plugin/skills/new-app/scripts/create.mjs --name "Trip Notes" --id com.example.tripnotes --clients ios,android,flutter,web
```

## Write a screen

With the TypeScript server, markup is type-checked JSX:

```tsx
import { HyperServer } from "hyper-native";

const app = new HyperServer();
app.get("/", () => <app href="/home" />);
app.get("/home", () => (
  <screen title="Trips">
    <list>
      <item title="Lisbon" subtitle="May 3 to 9" get="/trips/7" open="push" />
    </list>
  </screen>
));
await app.listen(4100);
```

[The components](components/index.mdx) are all there is to draw with, until you [add your own](own-components.md).

## Add it to a project you have

Take the version from the latest [release](https://github.com/mtwichel/hyper_native/releases). None is on a registry yet.

| | |
| --- | --- |
| Server | `npm install https://github.com/mtwichel/hyper_native/releases/download/v0.3.0/hyper-native-0.3.0.tgz` |
| SwiftUI | Add the package `https://github.com/mtwichel/hyper_native`, product `HyperNative` |
| Compose | `io.github.mtwichel:hyper-native:0.3.0`, from the Maven repository `https://raw.githubusercontent.com/mtwichel/hyper_native/maven` |
| Flutter | `git: { url: https://github.com/mtwichel/hyper_native.git, path: flutter, ref: v0.3.0 }` |
| Web | `npm install https://github.com/mtwichel/hyper_native/releases/download/v0.3.0/hyper-native-web-0.3.0.tgz` |

For the server, set `"jsx": "react-jsx"` and `"jsxImportSource": "hyper-native"` in `tsconfig.json`.

Each client is then one view with the address of the server:

```swift
HyperView(url: url, registry: .app)
```

## Try the example

A coffee shop, with one server and an app for each client. It needs Node 22 or later.

```bash
npm install
npm run coffee
```

The web app is then at `http://localhost:4100`, and `http://localhost:4100/_inspect` shows every request and answer.
[The README](../README.md#run-the-example) says how to run the others.
