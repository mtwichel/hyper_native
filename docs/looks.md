---
title: Colors and fonts
description: Give each client the colors and fonts of your brand.
---

Each client takes its colors and fonts from one place. Leave out what should look as the system has it.

| Client | |
| --- | --- |
| SwiftUI | The `theme` of `HyperView` |
| Compose | The `MaterialTheme` around `HyperView` |
| Flutter | `theme` and `darkTheme` of `MaterialApp` |
| Web | `--hyper-…` variables in CSS |

```swift
HyperView(
  url: url, registry: .app,
  theme: Theme(accent: .brown, background: Color(light: .white, dark: .black)))
```

```css
:root {
  --hyper-accent: light-dark(#7a4a2b, #e0a378);
  --hyper-background: light-dark(#faf6f1, #17120e);
}
```

## Colors from the server

The server can replace the colors, and only those, without a new build. The shell names an address, which answers with a `<theme>`:

```xml
<app theme="/theme">...</app>
```

```xml
<theme>
  <color name="accent" value="#7b4f2e" dark="#f0bd95"/>
</theme>
```

The app saves it for the next launch, and whatever it leaves out stays as the app was built. A first launch shows the
built-in colors until it arrives. [The rules](protocol.md#the-theme).

## Which value colors what

| | iOS | Android and Flutter | Web |
| --- | --- | --- | --- |
| Page | `background` | `surfaceContainerLow` | `--hyper-background` |
| Row of a list | `row` | `surfaceContainerLowest`, in dark mode `surfaceContainerHigh` | `--hyper-surface` |
| Accent | `accent` | `primary` | `--hyper-accent` |
| `tone="secondary"` | `secondary` | `onSurfaceVariant` | `--hyper-muted` |
| `tone="success"`, `warning` | `success`, `warning` | Fixed, unless the server sends them | `--hyper-success`, `--hyper-warning` |
| `tone="danger"` | `danger` | `error` | `--hyper-danger` |
| Titles of screens | `titleFont` | `titleLarge`, and `headlineMedium` for a large one | `--hyper-font` |
| Other text | `bodyFont` | The rest of the `typography` or `textTheme` | `--hyper-font` |

On Android and Flutter also set `onPrimary`, `primaryContainer`, `onSurface` and the other `surface…` colors, since bars,
menus and inputs use them.
