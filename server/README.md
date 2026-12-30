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
`new HyperServer({ auth })` asks for a user on every route except those added to `app.public`.

`reply(markup, { cache: { staleWhileRevalidate: 86400, staleIfError: 604800 } })` lets the app keep a copy
of a screen, in seconds: it opens at once, and works with no connection. The server adds an `ETag` and
answers 304 by itself. Every change to what such a screen shows must then name one of its `groups` in
`invalidates`. The [protocol](https://github.com/mtwichel/hyper_native/blob/main/docs/protocol.md#the-on-device-cache)
has the rules.

Set `"jsx": "react-jsx"` and `"jsxImportSource": "hyper-native"` in `tsconfig.json`.
