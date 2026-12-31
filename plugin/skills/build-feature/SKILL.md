---
name: build-feature
description: Write or change screens, forms, lists, navigation, search, polling or badges in a hyper_native app. Use before editing the server's views or routes in a project that depends on hyper-native, or when the user asks how something should work in its markup protocol.
---

# Build a feature

The server answers requests with markup, and the client draws it natively. A feature is a route
and a view. No client changes unless you need a component that does not exist yet.

Read [references/protocol.md](references/protocol.md) before your first change in a session. It
is the whole protocol. [references/components.md](references/components.md) lists every built-in
tag, its attributes and the icons. [references/patterns.md](references/patterns.md) has working
code for the common cases: copy the closest one.

## How to think about it

1. **What does each tap do?** Write it as: this element sends this request, and the response goes
   there. If you can't, the screen is not designed yet.
2. **New screen or part of this one?** A new screen: `open="push|sheet|cover"`. Part of this
   one: `target` and a fragment. Never both on one control.
3. **What else is now wrong on screen?** After a change, other live screens may be out of date.
   You know the new markup and it is small, such as a badge: send an `<update>`. Otherwise put the
   screens in a cache group and invalidate it.
4. **What if it fails?** Answer a bad form with 422 and the whole form again, filled in, with an
   `error` on the field.
5. **May the device keep it?** Without `cache` in the `reply`, the app keeps no copy. With it, the
   screen opens at once and works offline. Most screens and the shell suit
   `{ staleWhileRevalidate: 86400, staleIfError: 604800 }`. Leave out the first where an old value would
   mislead, and leave out `cache` for secrets. Then every change to what the screen shows must
   invalidate one of its groups, even when an `<update>` already corrects it. Keep the shell out of groups.

## Rules

- State lives on the server. There are no client variables, conditions or scripts. If you want
  one, the answer is another request, or a registered component for something like dragging.
- Say what, not how: no colors, fonts or pixel sizes in markup. Use `style`, `tone`,
  `placement`. A look that needs more is a native component.
- Give an `id` to whatever you target or update, and use the same id in the replacement. With
  `swap="outer"`, the default, a replacement without the id can be updated only once.
- `delete`, `post`, `put` and `patch` for changes, never `get`: clients repeat a `get` freely.
- Escape nothing yourself. JSX does it. Never build XML from strings.
- Old app versions stay installed. Don't remove or rename a component or attribute that a
  released client uses, and give new components a `<fallback>`.
- Check permission on the server for every route. A hidden button protects nothing. For signing in,
  use the `add-auth` skill.

## Finish

Add a test for what the server decides, with the `TestClient` from `hyper-native/testing`: open a screen, `tap`, `fill`,
and look at what is there. `server/test/` has examples, and "Tests" in
[the server's guide](https://mtwichel.github.io/hyper_native/server/#tests) the rest. Run `npm test`. Then use the `run-and-debug` skill to see it in a real client, because the types
can't tell you whether it looks right.
