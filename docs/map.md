---
title: Maps
description: Pins on a native map, from a package that only apps with a map carry.
---

A `<map>` shows places as pins, and a tap on one runs its control, as a tap on a row does. It is in a package of its own,
since a map needs a library, and often a key. An app without the package is no larger, and shows the `fallback`.

```tsx
<map id="shops" label="Shops near you">
  <slot id="pins">
    <pin id="soho" latitude={51.513} longitude={-0.136} title="Soho" get="/shops/soho" open="sheet" selected />
    <pin id="bank" latitude={51.513} longitude={-0.089} title="Bank" get="/shops/bank" open="sheet" />
  </slot>
  <fallback><text>Update the app to see the map.</text></fallback>
</map>
<list>
  <item title="Soho" subtitle="12 Dean Street" get="/shops/soho" open="sheet" />
  <item title="Bank" subtitle="3 Poultry" get="/shops/bank" open="sheet" />
</list>
```

| `map` | |
| --- | --- |
| `id` | What a `target` or an `<update>` names. |
| `label` | What a screen reader calls it: "Map" by default. |
| `ratio` | Its width divided by its height, 1.5 by default. |

| `pin` | |
| --- | --- |
| `latitude`, `longitude` | The place, in degrees. A pin without a valid one is left out. |
| `title` | What it is. A screen reader says it. |
| `selected` | Whether it stands out. |
| `get`, `open`, `target` and so on | [What a tap does](components/index.mdx#what-every-control-can-do). A pin without a request can't be tapped. |

**Put a list next to the map.** Each pin is a button for a screen reader, but one that the user has moved off the map can't be
reached, and on a map nobody can tell which place is nearest or read an address. A list of the same places has all of that.

## Changing the pins

The map shows all of its pins at first. After that, only the user moves it, so an answer can change the pins while they look:

```tsx
app.get("/shops/open", () => (
  <response>
    <update target="#pins" swap="inner">{/* the pins of the shops that are open */}</update>
    <update target="#soho" selected={true} />
    <update target="#bank" selected="" />
  </response>
));
```

The empty `selected` removes the attribute. Replace what is in a `slot`, as here, rather than in the map, which would replace the
`fallback` too. Give each pin an `id`, so that it stays the same pin.

A new map, such as one that replaces the old one or is on a new screen, shows all of its pins again.

## The server

The types are not there until you import them, so that a server whose apps have no map can't send one by mistake:

```ts
import "hyper-native/map";
```

## The apps

The packages are in the releases after 0.3.0. Use the same version as the client's.

**SwiftUI.** Add the product `HyperNativeMap` of the package that you have already, `https://github.com/mtwichel/hyper_native`.
It uses Apple's MapKit, which needs no key.

```swift
import HyperNativeMap

registry.addMap()
```

**Compose.** Add `io.github.mtwichel:hyper-native-map:0.3.0`, from the same Maven repository. An app that was made with 0.3.0 or
earlier lets only one package come from there: in `settings.gradle.kts`, change `includeModule("io.github.mtwichel", "hyper-native")`
to `includeGroup("io.github.mtwichel")`. It uses [MapCompose](https://github.com/p-lr/MapCompose).

```kotlin
import dev.hypernative.map.MapTiles
import dev.hypernative.map.addMap

val registry = Registry { addMap(MapTiles(url = "…", attribution = mapOf("© OpenStreetMap" to "https://www.openstreetmap.org/copyright"))) }
```

**Flutter.** Add `hyper_native_map: { git: { url: https://github.com/mtwichel/hyper_native.git, path: map/flutter, ref: v0.3.0 } }`,
with the same `ref` as `hyper_native`. It uses [flutter_map](https://docs.fleaflet.dev), on Apple's systems too.

```dart
import 'package:hyper_native_map/hyper_native_map.dart';

final registry = Registry()
  ..addMap(const MapTiles(url: '…', attribution: {'© OpenStreetMap': 'https://www.openstreetmap.org/copyright'}));
```

**Web.** `npm install https://github.com/mtwichel/hyper_native/releases/download/v0.3.0/hyper-native-web-map-0.3.0.tgz`. It uses
[Leaflet](https://leafletjs.com).

```ts
import { addMap } from "hyper-native-web-map";
import "hyper-native-web-map/style.css";

addMap(registry, { url: "…", attribution: { "© OpenStreetMap": "https://www.openstreetmap.org/copyright" } });
```

The libraries have licenses that allow use in any app: Apache 2.0, BSD 3-Clause and BSD 2-Clause.

## Where the pictures come from

Outside Apple's MapKit, a map is made of square pictures, called tiles, from a service that you choose. There is no default, since each
has its own terms. `url` is the service's address with `{z}`, `{x}` and `{y}` in it. `{r}` becomes `@2x` on a sharp screen, for a service
that has such pictures. `attribution` is who made the map, which the map always shows: nearly every service asks for that.
`maxZoom` is the closest that the service has pictures for, 19 by default. On Android it can be 20 at most.

One service, and one address, works in all three clients. With [MapTiler](https://docs.maptiler.com/cloud/api/maps/), for example:

```
https://api.maptiler.com/maps/streets-v4/256/{z}/{x}/{y}{r}.png?key=YOUR_KEY
```

This library's tests use pictures of their own. No service has been tried with it.

### OpenStreetMap's own server

`https://tile.openstreetmap.org/{z}/{x}/{y}.png` needs no key, and is good for trying things out. It is run by volunteers, and
[its policy](https://operations.osmfoundation.org/policies/tiles/) promises nothing: it can block an app without notice. Don't ship an app
that depends on it. The policy asks for these, among others:

- **The attribution**, in sight, as above.
- **A name for the app.** The Android and Flutter clients send the app's id and version as the `User-Agent`.
- **A `Referer` on the web.** Browsers send it, unless your page has a `Referrer-Policy` that forbids it, such as `no-referrer`.
- **A cache.** The Android and Flutter clients keep the pictures on the device, and a browser does so itself.
- **No downloading ahead**, such as for use offline. No client does that.

### Keys

Anyone can read a key that is in an app or a page, so treat it as public, and limit what it can do at the service:

- Make one key for each client, so that you can replace one without the others.
- Limit the key for the web to your domains, and the key for an app to its `User-Agent`, if the service can.
  [How MapTiler does it](https://docs.maptiler.com/guides/maps-apis/maps-platform/how-to-protect-your-map-key/). In an app this only
  keeps out the careless, since a `User-Agent` can be copied.
- Set a limit on what may be spent, or an alert.
- Give the key to the build, as you do with other settings, rather than keep it in the repository.

To replace a key without a new build, run the tiles through your own server, if the service's terms allow it.

## What it does not do

- Lines, areas, the user's own position, or groups of pins that are close together. For those,
  [register a component of your own](own-components.md).
- Pins on both sides of the 180° meridian, such as Fiji's, make the map begin with the whole world.
- Dark pictures at night, outside MapKit.
