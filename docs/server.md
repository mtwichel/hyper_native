---
title: The TypeScript server
description: How the server library answers requests, and how an app can change that.
---

Any server that can write XML would do. This one has type-checked JSX and routes, and no dependencies.
[Get started](start.md#write-a-screen) shows the smallest one, and [its README](../server/README.md) lists its options.

## Paths and methods

A route is a method and a path, such as `app.get("/orders/:id", …)`. A `:name` stands for one part of the path, and the
handler gets it decoded in `params`. The first route that matches wins.

| Request | Answer |
| --- | --- |
| A path without a route | 404, with [your own screen](#not-found) if there is one |
| A path that has routes, but none for this method | 405, and `Allow` lists the methods it has |
| `HEAD`, where there is a `get` | The status and headers of the `get`, without the body. The handler sees a `GET`. |
| A path that can't be decoded, such as `/orders/%E0%A4%A` | 400 |

None of these is logged as an error.

**A slash at the end makes another path.** `/orders/` is a 404 if only `/orders` has a route, as is `/orders//7`.

## Headers

`reply` has options for the headers that the protocol knows, such as `cache`, `cookies` and `close`. `headers` is for
all others:

```tsx
app.get("/recovery-code", ({ user }) =>
  reply(<RecoveryScreen user={user} />, { headers: { "Cache-Control": "no-store", Link: ["</a>; rel=next", "</b>; rel=prev"] } }));
```

- **A header that the library sets itself is replaced by yours**, whatever the case of its name: `Cache-Control`, `Content-Type`, a `Nav-` header.
  With `cache`, an `ETag` of yours also decides whether the answer is a 304. Only `Set-Cookie` is different: yours is sent as well as those in `cookies`.
- They are sent with every status, a 304 included, and also when there is no markup.
- A line break, or anything else that a header can't carry, is percent-encoded. So a value from a user can't
  add a header of its own. A name with something like that in it is an error.

## Not found

Someone who follows an old link should see a screen that says so and leads somewhere. Without one, the app can only say
that something went wrong.

```tsx
const app = new HyperServer({
  notFound: ({ headers }) =>
    headers["hyper-request"] === "fragment" ? reply(undefined, { message: "That's gone." }) : <NotFoundScreen />,
});

app.get("/orders/:id", ({ params }) => {
  const order = store.order(params.id);
  return order ? <OrderScreen order={order} /> : notFound();      // from "hyper-native"
});
```

It answers every address without a route, and each route that returns `notFound()`. The status is 404, unless the answer has another one.

- A `<screen>` shows wherever a screen was to open: a tab, a pushed screen or a sheet, and a link from outside.
- In answer to a tap that wanted a fragment, a `<screen>` takes the place of the one that the user is on. A message, as above, leaves that alone.
  `hyper-request` says which it is.
- **With `auth`, someone who is signed out gets the `signedOut` answer** for an address without a route, as for any other that needs
  a user. So they don't learn which addresses exist, not even by trying another method. The link opens after signing in, as usual. Without `notFound`, it is an empty 404.

## The log

The server prints a line for each request, such as `GET /orders/7 200`, once it has answered. `log` replaces that, or turns it off
with `false`:

```tsx
const app = new HyperServer({
  log: ({ method, path, status, took }) => logger.info({ method, path, status, took }),   // `took` is in milliseconds
});
```

- It gets every request that reaches the routes, also those that end in a 400, 404, 405 or 500, and a 413. What a middleware answers by
  itself, such as a file of the web app, is not logged. For those, log in a middleware of your own.
- Errors are apart from this. They go to `console.error`, and to [`onError`](../server/README.md).

**Queries are not in the log, and shouldn't be.** A sign-in callback has its `code` and `state` there, a signed address its
signature, and a search what someone typed. If you log addresses in a middleware, leave out `url.search`. A proxy or a host in front of
the server often logs whole addresses too, so check what yours keeps. The path is logged, so put no secret in that.

## Middleware and errors

`app.use` takes a function that gets the request and `next`, and returns a response. The first one added is the outermost:

```tsx
app.use(async (request, next) => {
  if (isTooMany(request)) return { status: 429, headers: { "Retry-After": "60" } };
  const response = await next();
  return { ...response, headers: { ...response.headers, "X-Version": version } };
});
```

To hand something to the routes, use a key of its own. It has a type, and nothing that a client sends can be mistaken for it, as a
made-up header of the request could:

```tsx
const currentShop = new ValueKey<Shop>("shop");                     // from "hyper-native"

app.use(async (request, next) => {
  request.values.set(currentShop, await findShop(request.url.hostname));
  return next();
});
app.get("/menu", ({ values }) => <MenuScreen shop={values.get(currentShop)} />);
```

`auth.user`, `notFound` and `onError` have `values` too. `get` throws if no middleware has set the key, and `has` says whether one did.
`request.cookies` has the cookies that came, and `withCookies(response, request, { name: value })` sets some. [Visitors without an account](auth/visitors.md)
uses all of these for a bag that is there before signing in.

An error in a middleware is one in a route: `onError` answers it, and `user` is undefined if the route had not run yet.
An `onError` must not count on what that middleware does.

## Tests

A `TestClient` uses the app as a person would, with no device and no port. It follows [the protocol's](protocol.md#where-a-response-goes) rules for
what an answer does, so a test reads like someone using the app:

```ts
import { TestClient } from "hyper-native/testing";

test("a new item is on the list", async () => {
  const user = new TestClient(createApp(new Store()));
  await user.open();
  await user.tap("New item");
  assert.deepEqual(user.places, ["/items", "sheet /items/new"]);
  await user.fill("Title", "Tea");
  await user.tap("Add");
  assert.deepEqual(user.places, ["/items"]);
  assert.ok(user.has("Tea"));
});
```

| | |
| --- | --- |
| `open()`, `open("/items/7")` | Opens the app, or an address as a link does. `open()` again is a new launch. |
| `find`, `findAll`, `has` | Look on the visible screen for `"#id"`, a label (a `label`, `title`, `name`, `placeholder` or its words), or attributes such as `{ tag: "item", title: "Tea" }`. `find` wants exactly one. An element has `get("badge")`, `text`, `children`, and `find` for what is in it. |
| `tap`, `back` | Run a control or a tab, and go back. `run` is for a control that has a `trigger`. |
| `fill`, `value`, `submit` | Enter a text, a number, `true`, a choice, several, or a `File`, read what an input holds, and send a form |
| `question`, `confirm`, `cancel` | What a `confirm` or a form's `guard` asks, and the answer |
| `screen`, `places`, `tab`, `find("#tab-orders")` | What is open |
| `status`, `message`, `cookies` | The latest status and `Nav-Message`, and the cookies that it keeps. **Two clients are two people.** |
| `outside`, `comeBack` | What went to the browser, the share sheet or the clipboard, and the way back from a [page for signing in](auth/browser.md) |

- What a user would only see as "Something went wrong" is an error in the test: a `target` that is not on the screen, a 500 or 404 without markup,
  a screen that is not XML, or a tap on something that is no control.
- The options have `headers`, such as a token or another `Hyper-Client`, `cookies`, and `origin`, which is `https://app.test`. Name inputs of your own
  with what they hold at first: `{ inputs: { "cup-size": "m" } }`.
- It keeps no copies of screens, never asks for the theme, and sends no token for notifications. A file for a storage service goes nowhere.
  It can't say how something looks: for that, run a client.

## Inside another server

`app.listen(4100)` is one way in. The other is `app.fetch`, which takes a standard `Request` and returns a `Response`, with no
port. It gives the same answers, and middleware, forms, files and `maxBodyBytes` work the same: `listen` is built on it. So the app can share a port with
an API, such as one made with [Hono](https://hono.dev):

```ts
import { serve } from "@hono/node-server";
import { Hono } from "hono";
import { createApp } from "./app.tsx";

const shop = createApp(store);
const server = new Hono();
server.get("/api/health", (c) => c.json({ ok: true }));
server.all("*", (c) => shop.fetch(c.req.raw));      // everything else
serve({ fetch: server.fetch, port: 4100 });
```

Give it the whole address, as here, and not a part of it with `mount("/shop", …)`: the addresses in the markup begin at the root
of the server. A cookie is `Secure` if the address of the request, or `X-Forwarded-Proto`, is `https`.

Bun, Deno and Workers start from an object with a `fetch`: `export default { fetch: shop.fetch }`.

### What needs Node

| Part | Needs |
| --- | --- |
| Routes, JSX, `app.fetch`, `returnTo` | The modules `node:buffer` and `node:crypto`. On Workers, turn on the `nodejs_compat` flag. |
| `app.listen` | `node:http`, so Node or something with all of it |
| `web()`, from `hyper-native/web` | The file system. Elsewhere, let the host serve the web client's files. |
| `inspector()`, from `hyper-native/inspector` | The file system too, and one process that keeps running |

The library is developed and tested on Node only.
