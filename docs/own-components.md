---
title: Your own components
description: Register a native view, and let the server use it by name.
---

[The built-in components](components/index.mdx) and your own are the same thing: a tag, and a native view that is registered for it.
Add one for a branded look, for something that runs on the device such as a slider, or for an animation.
[Pins on a map](map.md) are ready to use, in a package of their own.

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

A component can hold other elements. SwiftUI and Flutter have them as `node.children`, Compose as `node.Children()`, and the web puts them in
an element with `node.fill(element)`. In Compose, `node.children` also has them one by one, for a lazy layout that draws only
those in view:

```kotlin
component("drink-shelf") { node ->
    LazyRow { items(node.children, key = { it.key }) { it.Content() } }
}
```

For most of those, the built-in [`carousel`](components/carousel.mdx) will do.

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

## When it is disabled

A component or an input with [`disabled="true"`](protocol.md#turning-something-off) looks disabled, says so to a screen
reader and takes no tap. You write nothing for it. To draw it in your own way, read `node.isDisabled`.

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

## See it while you write it

`HyperPreview` draws a piece of markup with your registry and theme. It needs no server, and no other part of the app.

In Xcode:

```swift
#Preview {
  HyperPreview(#"<drink-card name="Latte" price="$4.50"/>"#, registry: .coffee, theme: .coffee)
}
```

In Android Studio, with the usual `ui-tooling-preview` and `ui-tooling`. The theme is the `MaterialTheme` around it:

```kotlin
@Preview
@Composable
fun DrinkCardPreview() = CoffeeTheme {
    HyperPreview("""<drink-card name="Latte" price="$4.50"/>""", coffeeRegistry)
}
```

In Flutter, it is a widget for a widget preview, or for any screen of yours. The theme is the one around it:

```dart
@Preview()
Widget drinkCard() => HyperPreview(r'<drink-card name="Latte" price="$4.50"/>', registry: registry);
```

On the web, `preview` draws in an element of any page, such as a story in Storybook. The theme is the page's style sheet:

```ts
const stop = preview(host, '<drink-card name="Latte" price="$4.50"/>', { registry });
```

The markup is one or more elements, or a whole `<screen>`. Rows are drawn as in the app only in a `<screen>` with a `<list>`.
Markup that can't be read shows what is wrong with it. On the web it is an error.

## Test it

The controls in a preview work, but nothing is sent. `SentRequests` has what would have been, as `GET /menu?page=2` or
`POST /bag size=large`. No screen opens, and a `confirm` counts as agreed to. What a control opens outside the app, shares or
copies is left out.

A test can also compare pictures, with the platform's own tools or any library for it.

**SwiftUI.** SwiftUI has no taps in unit tests. `tap` does what a tap on the element with that `id` does, and `enter` fills in the
input with that `name`. They don't press your view itself. For that, use a UI test.

```swift
@Test @MainActor func drinkCard() async throws {
  let sent = SentRequests()
  let preview = HyperPreview(
    #"<drink-card id="latte" name="Latte" post="/bag"/>"#, registry: .coffee, theme: .coffee, sent: sent)
  try await preview.tap("latte")
  #expect(sent.requests == ["POST /bag"])

  // Compare it with one that you have saved.
  let picture = ImageRenderer(content: preview).cgImage
}
```

**Compose**, on a device, or on your computer with Robolectric:

```kotlin
@get:Rule val compose = createComposeRule()

@Test fun drinkCard() {
    val sent = SentRequests()
    compose.setContent {
        CoffeeTheme { HyperPreview("""<drink-card name="Latte" post="/bag"/>""", coffeeRegistry, sent = sent) }
    }
    compose.onNodeWithText("Latte").performClick()
    compose.waitForIdle()
    assertEquals(listOf("POST /bag"), sent.requests)

    val picture = compose.onRoot().captureToImage()
}
```

**Flutter**

```dart
testWidgets('a drink card', (tester) async {
  final sent = SentRequests();
  await tester.pumpWidget(MaterialApp(
    theme: coffeeTheme,
    home: HyperPreview('<drink-card name="Latte" post="/bag"/>', registry: registry, sent: sent),
  ));
  await tester.tap(find.text('Latte'));
  await tester.pumpAndSettle();
  expect(sent.requests, ['POST /bag']);

  await expectLater(find.byType(HyperPreview), matchesGoldenFile('drink_card.png'));
});
```

**Web**, in a browser or with jsdom. A picture needs a browser, such as Playwright's.

```ts
const sent = new SentRequests();
const stop = preview(document.body, '<drink-card name="Latte" post="/bag"/>', { registry, sent });
document.querySelector<HTMLElement>("[role=button]")!.click();
await new Promise((done) => setTimeout(done));
assert.deepEqual(sent.requests, ["POST /bag"]);
stop();
```

## Apps that don't have it yet

An app that is installed can meet a newer server. Say what it should show instead:

```xml
<drink-card name="Latte" price="$4.50">
  <fallback><item title="Latte" detail="$4.50"/></fallback>
</drink-card>
```

Without a `fallback`, a debug build shows a placeholder, and a release build shows nothing.

[The plugin's guide](../plugin/skills/add-component/SKILL.md) has all that a node can do, in each client.
