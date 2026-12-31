# hyper-native

The server side of [hyper_native](https://github.com/mtwichel/hyper_native): type-checked JSX
that becomes the protocol's XML, routes, middleware and a request inspector. No dependencies.

```tsx
import { HyperServer } from "hyper-native";

const app = new HyperServer();
app.get("/", () => <app href="/home" />);
app.get("/home", () => <screen title="Home"><text>Hello</text></screen>);
await app.listen(4100);
```

`app.use(web({ folder }))`, from `hyper-native/web`, also serves a
[web client](https://github.com/mtwichel/hyper_native/tree/main/web) from the same addresses. It knows the
usual types of image and font. For another, add `types: { ".mp3": "audio/mpeg" }`.

`reply(markup, { cookies: { session: { value, maxAge } } })` sets a cookie, and `null` deletes one.
A component may be `async` and load its own data. Those next to each other load at the same time, and an error
in one is an error in the handler. It can't have a prop named `key`, which JSX keeps for itself: that is a type error. How to
[organize an app with many features](https://github.com/mtwichel/hyper_native/blob/main/plugin/skills/build-feature/references/patterns.md#an-app-with-many-features).

`new HyperServer({ auth })` asks for a user on every route except those added to `app.public`.

`new HyperServer({ onError })` decides what the user sees when a handler, a middleware or `auth.user` throws. It gets the
error and the request, and answers as a handler does, with status 500 unless it says otherwise. Without it, or
if it returns undefined, the answer is an empty 500. An error is logged, unless the answer's
status is below 500, such as a 409 for something that isn't allowed. To log one of those, use `console.error` in
`onError`. If `auth.user` throws, a public
route still runs, with `user` undefined, and `onError` is not asked.

`new HyperServer({ notFound })` answers an address without a route, and each route that returns `notFound()`, such as for an
order that is gone. Its status is 404. With `auth`, someone who is signed out gets the `signedOut` answer instead.

Middleware can hand typed values to the routes: `request.values.set(key, value)`, with a `new ValueKey<Shop>("shop")` as the key, and
`values.get(key)` in the route. No client can send one. [Sessions for visitors](https://mtwichel.github.io/hyper_native/auth/visitors/) are made with it.

`await app.fetch(request)` answers a standard `Request` with a `Response`, with no port, so the app can be
[part of another server](https://mtwichel.github.io/hyper_native/server/#inside-another-server), such as one made with Hono.

It prints the method, path and status of each request, without the query. `new HyperServer({ log })` takes a function of your
own instead, or `false`.

A form with a `file-field` arrives with `files`, each with the `field`, `name`, `type` and `content` (a `Buffer`).
A request may have 1 MB, files included, and a larger one gets a 413. For more, use
`new HyperServer({ maxBodyBytes: 10_000_000 })`. All of it is held in memory.

`reply(markup, { cache: { staleWhileRevalidate: 86400, staleIfError: 604800 } })` lets the app keep a copy
of a screen, in seconds: it opens at once, and works with no connection. The server adds an `ETag` and
answers 304 by itself. Every change to what such a screen shows must then name one of its `groups` in
`invalidates`. The [protocol](https://mtwichel.github.io/hyper_native/protocol/#the-on-device-cache)
has the rules.

`<app theme="/theme">` names a route that answers with a `<theme>`, whose colors replace the app's own. Give its `reply` a
`cache` too, so that it has an `ETag`. With `auth`, add it to `app.public`.

`TestClient`, from `hyper-native/testing`, uses the app as a person would, for
[tests without a port](https://mtwichel.github.io/hyper_native/server/#tests).

[The guide](https://mtwichel.github.io/hyper_native/server/) says how it answers an unknown path, another method or a `HEAD`.

`npx hyper-native check` names the components and icons that your server has and one of your clients lacks:
[Find what is missing](https://mtwichel.github.io/hyper_native/own-components/#find-what-is-missing).

`import "hyper-native/map"` adds the types of `<map>` and `<pin>`, for apps with
[the map package](https://mtwichel.github.io/hyper_native/map/).

Set `"jsx": "react-jsx"` and `"jsxImportSource": "hyper-native"` in `tsconfig.json`.
