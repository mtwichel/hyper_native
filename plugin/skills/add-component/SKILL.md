---
name: add-component
description: Add or change a custom native component or input (SwiftUI, Compose, Flutter or web) in a hyper_native app, so the server can use it as a tag. Use when the built-in tags can't show something, such as a chart, map, rating, card or custom picker, or when an app shows "Unknown component".
---

# Add a native component

A component is a tag with attributes. The server names it, and each client draws it with a real
view. All the sides must agree, so change them all in one go.

## First, is it needed?

`column`, `row`, `carousel`, `list`, `grid`, `item`, `badge`, `progress`, `image` and `text` with a `style` or `tone`
cover a lot, and need no new app release. Add a component for a branded look, something
interactive on the device such as a slider, or an animation between states.

For pins on a map, add the map package instead: https://mtwichel.github.io/hyper_native/map/ has the steps for
each client, and the terms and keys of the services that a map's pictures come from.

## 1. Design the tag

- Name it for what it shows: `trip-card`, not `blue-box`. Use dashes, lowercase.
- Attributes are strings that carry meaning, already formatted: `price="$4.50"`, `step="2"`.
  No layout, and no business rules left for the client to work out.
- One control per component, on the element itself. A tap anywhere runs it, except on a control among its
  `children`, which gets its own taps.
- An **input** also has a `name`, and its value goes with the form it is in. Use one only for
  what the user fills in and then sends. If the server owns the value, as with a tick in a
  checklist, use a component with `put` and `delete` and `target="this"`.
- An `item` takes any component in its `<leading>` or `<trailing>`, such as a ring or an avatar. A row with
  another layout is one component: the whole row, not only the chart in it.

## 2. Server types

In `server/src/components.d.ts`. `Control` brings `id`, `get`, `open` and the rest:

```ts
"trip-card": Control & { name: string; dates: string; favorite?: boolean };
"star-rating": Control & { name: string; value: string };
```

If a client will not have it, put `/** @missing web: it shows the fallback */` above the tag, with the names of those clients.

## 3. Every client the project has

Write an ordinary view that knows nothing about the server, in its own file next to the one that
registers it. Xcode finds new files in `ios/App/` by itself. Then register it.
Handle a missing attribute in each: another server version may not send it. Give it an
accessibility label, and check it in dark mode and with large text.

**SwiftUI**, in the `Registry` extension in `ios/App/App.swift`. Make `registry` a `var`.

```swift
registry.component("trip-card") { node in
  TripCard(name: node.string("name") ?? "", isFavorite: node.bool("favorite"))
}
registry.input("star-rating", default: { _ in "0" }) { node in
  StarRating(value: node.value)          // a Binding<String>
}
registry.icon("sailboat", systemName: "sailboat")
```

**Compose**, in the `Registry` block in `MainActivity.kt`.

```kotlin
component("trip-card") { node ->
    TripCard(name = node.string("name").orEmpty(), isFavorite = node.bool("favorite"))
}
input("star-rating", default = { "0" }) { node ->
    StarRating(node.value, onSelect = { node.value = it })
}
icon("sailboat", pathIcon("sailboat", "M11,13.5V2L3,13.5H11z…"))   // 24 by 24 path data
```

**Flutter**, on `_registry` in `flutter/lib/main.dart`, with `..`.

```dart
..component('trip-card', (context, node) =>
    TripCard(name: node.string('name') ?? '', isFavorite: node.boolean('favorite')))
..input('star-rating', initial: (_) => '0', (context, node) =>
    StarRating(value: node.value, onSelect: (value) => node.value = value))
..icon('sailboat', Icons.sailing)
```

**Web**, on `registry` in `web/main.ts`. A component returns an HTML element, and its styles go in
`web/app.css`.

```ts
registry.component("trip-card", (node) =>
  h("div", { class: "trip-card" }, node.string("name"), node.boolean("favorite") && "★"));
registry.input("star-rating", starRating, () => "0");   // node.value, and node.value = "3"
registry.icon("sailboat", "M11,13.5V2L3,13.5H11z…");          // 24 by 24 path data
```

An image or font of the app's own goes in `web/`, with nothing to set up: `import logo from "./logo.png"`
gives its address for an `<img>`, and `url("./brand.woff2")` works in `app.css`.

It is drawn anew after every change. To animate, or to keep focus inside it, return
`{ element, update }`: `update` then changes that same element, and `node` always holds what is
current. The same works for React, Vue or Lit: render in `update`, and unmount in `remove`. Use the
`--hyper-…` variables for colors, so that dark mode works.

| | SwiftUI | Compose | Flutter | Web |
| --- | --- | --- | --- | --- |
| Text | `string` | `string` | `string` | `string` |
| Yes or no | `bool` | `bool` | `boolean` | `boolean` |
| Whole number | `int` | `int` | `integer` | `number` |
| Decimal | `double` | `float` | `number` | `number` |
| Handle taps yourself | `handlesTaps: true` | `handlesTaps = true` | `handlesTaps: true` | `{ handlesTaps: true }` |

All also have `text`, `isBusy`, `isDisabled` and `isSelected`, and `children`, which on the web is `node.fill(container)`.

**A lazy layout**: in Compose, `node.Children()` draws all children at once. For your own row or grid that can be long, take them one by
one, and only those in view are drawn: `LazyRow { items(node.children, key = { it.key }) { it.Content() } }`. In SwiftUI and Flutter,
`node.children` works in a `LazyHStack` and a `ListView.builder` as it is.

**Icons, addresses, typing and rows** work as in the built-in components:

| | SwiftUI | Compose | Flutter | Web |
| --- | --- | --- | --- | --- |
| Icon that attribute `icon` names | `icon("icon")`, an `Image` | `icon("icon")`, an `ImageVector` | `icon('icon')`, an `IconData` | `icon("icon")`, an `SVGElement` |
| Registered icon of your choice | `iconNamed("sailboat")` | `iconNamed("sailboat")` | `iconNamed('sailboat')` | `iconNamed("sailboat")` |
| Built-in picture that `asset` names | `image("asset")`, an `Image` | `image("asset")`, for `painterResource` | `image('asset')`, an `ImageProvider` | `image("asset")`, an address |
| Address in `src`, from the screen's own | `url("src")` | `url("src")` | `url('src')` | `url("src")` |
| Image from it | `RemoteImage(url: node.url("src")) { $0.resizable() } placeholder: { hasFailed in … }` | `RemoteImage(node.url("src"), label, modifier)` | `RemoteImage(node.url('src'), placeholder: (context, {required hasFailed}) => …)` | `h("img", { src: url.href })` |
| Wait while the user types | `value(delay: Node.typingDelay)`, a `Binding` | `enter(text, Node.typingDelay)` | `enter(text, delay: Node.typingDelay)` | `enter(text, Node.typingDelay)` |
| Is it a row of a list itself? | `isRow` | `isRow` | `isRow` | `isRow` |
| Elements inside that you draw yourself, such as the bars of a chart | `nodes("bar")` | `nodes("bar")` | `nodes('bar')` | `nodes("bar")` |
| Does a tap do anything? | `isTappable` | `isTappable` | `isTappable` | `isTappable` |

- Register an icon once, and take it from the node. One that is missing is a question mark.
- Name a built-in picture on the registry, as with an icon: `registry.image("logo", Image(.logo))`, `image("logo", R.drawable.logo)`,
  `..image('logo', const AssetImage('assets/logo.png'))` and `registry.image("logo", logo)`. The server then has `<image asset="logo"/>`.
- `url` gives nothing unless the address is `http` or `https`. Show a placeholder then.
- Use the delay for an input that asks the server on every change, such as a search. Without its own
  request it makes no difference.

`disabled="true"` works without code: the component is dimmed and takes no tap. Read `isDisabled` only to draw it in
another way.

Handle taps yourself only when the component has
several places to tap, and call `node.perform()` from them.

**As a row in a list**, the clients differ:

- SwiftUI adds the row's padding. In Compose, in Flutter and on the web the component adds its own: 16
  at the sides, 10 above and below, and a height of at least 56. If it is also used outside lists,
  do so only when `node.isRow`.
- On iOS, a row that opens a screen has a chevron. Draw it in your component when
  `node.string("get") != nil`. The others have none.
- `<swipe-actions>` inside the component works without any code.

## 4. Use it, with a fallback

Apps that are already installed don't have the component. Put what they should show inside:

```tsx
<trip-card name={trip.name} dates={trip.dates} get={`/trips/${trip.id}`} open="push">
  <fallback><item title={trip.name} subtitle={trip.dates} /></fallback>
</trip-card>
```

If its attributes change in a way that breaks older apps, make a new tag or raise the catalog
from `…/1` to `…/2` in every client, and read the `Hyper-Catalogs` header on the server.

## 5. Check

`npm run check` names each client that lacks a component from `components.d.ts`, or an icon that the markup names. An app
from before 0.4.0 needs `&& hyper-native check` at the end of its `check` script. It reads the source and can't tell whether
the view works, so then:

See it without a server, in an Xcode or Compose preview, a Flutter widget or a page, and test what a tap sends:
`HyperPreview("<trip-card name=\"Lisbon\"/>", registry, …)`, or on the web `preview(host, markup, { registry })`. Pass a
`SentRequests` as `sent`, and read its `requests`, such as `POST /bag size=large`.

Build **every** client, not only the one you looked at: `run-and-debug` has the commands. Open the screen in each with the
`run-and-debug` skill. "Unknown component <trip-card>" in a debug build means that client's
registry lacks it, or the tags are spelled differently.
