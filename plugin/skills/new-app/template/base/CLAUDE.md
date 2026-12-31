# __NAME__

A server-driven native app built with [hyper_native](https://github.com/mtwichel/hyper_native).
The server in `server/` decides every screen and all behavior. The clients (__CLIENTS__) draw
its markup with native components, and hold only a URL, a theme and this app's own components.

- Change screens and rules in `server/src/`. `views.tsx` is markup, `app.tsx` is routes. No
  client needs a rebuild, except for a new component.
- Never put business rules, prices, lists or navigation decisions in a client.
- `npm run dev` runs the server, with an inspector at http://localhost:__PORT__/_inspect.
  `npm test` checks types and behavior, and that every client registers this app's components and icons.
- Run a client with its `run.sh`. The web client, if there is one, is at http://localhost:__PORT__. Set `SERVER=https://…/` to use another server.

With the `hyper-native` plugin, use its skills: `build-feature` before writing screens,
`add-component` for a new native component, `add-auth` for signing in, `run-and-debug` to check work in the real apps,
`upgrade` for a newer version of hyper_native.
