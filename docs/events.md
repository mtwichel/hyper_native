---
title: Follow what happens
---

Your server sees every request, but not everything: a screen shown from the device's copy, a return to a screen, or a request
that never arrived. The client can tell your app about these, which sends them to its own analytics or crash reports.

Give it `onEvent`. It is called on the main thread, with one event at a time.

```swift
HyperView(url: url, registry: .app, onEvent: { event in
  switch event.kind {
  case .screen: analytics.screen(event.url.path)
  case .control: analytics.track("tap", event.id ?? event.url.path)
  case .failure: crashReports.note("\(event.method ?? "") \(event.url.path) \(event.status ?? 0)")
  }
})
```

```kotlin
HyperView(url, registry, onEvent = { event ->
    when (event.kind) {
        HyperEvent.Kind.Screen -> analytics.screen(event.url.path)
        HyperEvent.Kind.Control -> analytics.track("tap", event.id ?: event.url.path)
        HyperEvent.Kind.Failure -> crashReports.note("${event.method} ${event.url.path} ${event.status}")
    }
})
```

```dart
HyperView(
  url: url,
  registry: registry,
  onEvent: (event) => switch (event.kind) {
    HyperEventKind.screen => analytics.screen(event.url.path),
    HyperEventKind.control => analytics.track('tap', event.id ?? event.url.path),
    HyperEventKind.failure => crashReports.note('${event.method} ${event.url.path} ${event.status}'),
  },
);
```

```ts
mount(document.body, {
  registry,
  onEvent: ({ kind, url, method, status, id }) => {
    if (kind === "screen") analytics.screen(url.pathname);
    if (kind === "control") analytics.track("tap", id ?? url.pathname);
    if (kind === "failure") crashReports.note(`${method} ${url.pathname} ${status}`);
  },
});
```

## The events

| `kind` | When |
| --- | --- |
| `screen` | A screen shows: a new one, one that something on top of it had covered, or that of another tab |
| `control` | The user has used a control, and has agreed if it asked something first |
| `failure` | A request got a status of 400 or more, no answer, or one that the client can't use |

| Field | |
| --- | --- |
| `url` | The address: of the screen, of the control's request, or of the request that failed. For a control without a request, such as `close` or `copy`, that of its screen. |
| `method` | Of that request, such as `POST` |
| `status` | Of the answer that the screen shows, or of the one that failed |
| `id` | The control's own `id` |

- **`url` has no query.** A form with `get` puts what the user entered there, and so can a redirect. Values of forms, and files, are
  in no other field either. So put what you want to tell apart in the path, such as `/drinks/tea` and not `/drinks?kind=tea`,
  and nothing in it that must stay private.
- A `screen` without a `status` shows a [copy](protocol.md#the-on-device-cache). In a browser, which keeps the copies itself, there always is one.
- A screen is told about when it has something to show. One that fails to load gives a `failure` alone. The same screen loading
  again, or the app coming back from the background, is not a new one.
- What needs no user, such as `trigger="appear"`, `every 5s` or `after 20s`, or a countdown that runs out, is not a `control`. An input with a request of its own is one, each time that it sends it.
- A `failure` without a `status` never got an answer. One with a status below 400 got something else than the markup it should be, and
  has no `method`. Pictures are not among the requests.
- An answer of 422 to a form, or 401 to someone who has to sign in, is a `failure` too. Leave out by `status` what you expect.
