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

## Which value colors what

| | iOS | Android and Flutter | Web |
| --- | --- | --- | --- |
| Page | `background` | `surfaceContainerLow` | `--hyper-background` |
| Row of a list | `row` | `surfaceContainerLowest`, in dark mode `surfaceContainerHigh` | `--hyper-surface` |
| Accent | `accent` | `primary` | `--hyper-accent` |
| `tone="secondary"` | `secondary` | `onSurfaceVariant` | `--hyper-muted` |
| `tone="success"`, `warning` | `success`, `warning` | Fixed | `--hyper-success`, `--hyper-warning` |
| `tone="danger"` | `danger` | `error` | `--hyper-danger` |
| Titles of screens | `titleFont` | `titleLarge`, and `headlineMedium` for a large one | `--hyper-font` |
| Other text | `bodyFont` | The rest of the `typography` or `textTheme` | `--hyper-font` |

On Android and Flutter also set `onPrimary`, `primaryContainer`, `onSurface` and the other `surface…` colors, since bars,
menus and inputs use them.
