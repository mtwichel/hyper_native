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
registry.icon("plane", systemName: "airplane")
```

```dart
registry.icon('plane', Icons.flight);
```

On Android and the web, an icon is the path data of a 24 by 24 drawing.

## Sounds

The server can name a sound in an answer, `reply(…, { sound: "paid" })`, if it is built into the app:

```swift
registry.sound("paid", Bundle.main.url(forResource: "paid", withExtension: "wav")!)
```

```kotlin
sound("paid", R.raw.paid)
```

```dart
registry.sound('paid', 'assets/paid.wav');
```

```ts
registry.sound("paid", "/sounds/paid.wav");
```

Use a short WAV file, which plays everywhere. An app without the sound does nothing, so [show it as
well](protocol.md#something-to-feel-or-hear).

## Apps that don't have it yet

An app that is installed can meet a newer server. Say what it should show instead:

```xml
<drink-card name="Latte" price="$4.50">
  <fallback><item title="Latte" detail="$4.50"/></fallback>
</drink-card>
```

Without a `fallback`, a debug build shows a placeholder, and a release build shows nothing.

[The plugin's guide](../plugin/skills/add-component/SKILL.md) has all that a node can do, in each client.
