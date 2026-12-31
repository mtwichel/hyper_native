---
title: Your own components
description: Register a native view, and let the server use it by name.
---

[The built-in components](components/index.mdx) and your own are the same thing: a tag, and a native view that is registered for it.
Add one for a branded look, for something that runs on the device such as a map, or for an animation.

The server names it, and says what is in it:

```xml
<drink-card name="Latte" price="$4.50" get="/menu/latte" open="push"/>
```

Every client draws it with a view that knows nothing about the server.

**SwiftUI**

```swift
registry.component("drink-card") { node in
  DrinkCard(name: node.string("name") ?? "", price: node.string("price") ?? "")
}
```

**Compose**

```kotlin
component("drink-card") { node ->
    DrinkCard(name = node.string("name").orEmpty(), price = node.string("price").orEmpty())
}
```

**Flutter**

```dart
registry.component(
  'drink-card',
  (context, node) => DrinkCard(name: node.string('name') ?? '', price: node.string('price') ?? ''),
);
```

**Web**

```ts
registry.component("drink-card", (node) =>
  h("div", { class: "drink-card" }, node.string("name"), node.string("price")));
```

The request belongs to the element, so a tap anywhere on it opens the drink. The view makes no requests itself.

## Types for the server

In TypeScript, add the tag to the ones that JSX knows:

```ts
import type { Control } from "hyper-native";

declare module "hyper-native/jsx-runtime" {
  namespace JSX {
    interface IntrinsicElements {
      "drink-card": Control & { name: string; price: string };
    }
  }
}
```

A component that opens another library's screen registers with `handlesTaps` and calls `node.perform()` when that is done.
[Taking payments](payments.md) is a complete example.

## Find what is missing

`npx hyper-native check`, which `npm test` runs in a new app, compares these types with what `ios/`, `android/`, `flutter/`
and `web/` register, and does the same for the icons in your markup. It reads the source, so nothing is built, and skips the
clients you don't have. It can follow an icon to a constant or a list in your code, but not to a database.

If a client lacks a component on purpose, say so. Without names, `@missing` means every client:

```ts
/** @missing web: it shows the fallback */
"seat-map": Control;
```

## Inputs

An input has a value that is sent with the form it is in. Register it with `input`, and use `node.value`:

```swift
registry.input("star-rating", default: { _ in "0" }) { node in
  StarRating(value: node.value)
}
```

## Icons

Each client maps a name to a symbol of its platform:

```swift
registry.icon("sailboat", systemName: "sailboat")
```

```dart
registry.icon('sailboat', Icons.sailing);
```

On Android and the web, an icon is the path data of a 24 by 24 drawing.

## Pictures

A picture that is built into the app shows at once, with no connection. Give it a name, for the `asset` of an
[`image`](components/image.mdx#built-in-pictures) or `avatar`:

```swift
registry.image("logo", Image(.logo))
```

```kotlin
image("logo", R.drawable.logo)
```

```dart
registry.image('logo', const AssetImage('assets/logo.png'));
```

```ts
import logo from "./logo.svg";

registry.image("logo", logo);
```

They are from the asset catalog, from `res/drawable`, and from the `assets` in `pubspec.yaml`. On the web it is an address, which the
browser keeps as it does any other. With esbuild's `dataurl` loader it is the picture itself.

A component of your own gets one with `node.image("asset")`.

## Apps that don't have it yet

An app that is installed can meet a newer server. Say what it should show instead:

```xml
<drink-card name="Latte" price="$4.50">
  <fallback><item title="Latte" detail="$4.50"/></fallback>
</drink-card>
```

Without a `fallback`, a debug build shows a placeholder, and a release build shows nothing.

[The plugin's guide](../plugin/skills/add-component/SKILL.md) has all that a node can do, in each client.
