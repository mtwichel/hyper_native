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

`reply(markup, { cookies: { session: { value, maxAge } } })` sets a cookie, and `null` deletes one.
`new HyperServer({ auth })` asks for a user on every route except those added to `app.public`.

Set `"jsx": "react-jsx"` and `"jsxImportSource": "hyper-native"` in `tsconfig.json`.
