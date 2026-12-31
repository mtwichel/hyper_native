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
| A path without a route | 404 |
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
