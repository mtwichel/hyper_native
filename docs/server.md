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
