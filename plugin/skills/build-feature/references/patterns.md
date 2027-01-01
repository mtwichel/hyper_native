# Patterns

Each has the view, then the route. `reply(markup, options)` adds a `status`, `groups`,
`invalidates`, `close`, `tab`, `open`, `message`, `haptic` or `sound` to an answer. `reply(undefined, …)` sends no markup.

## A list, and a screen for each row

```tsx
<list>
  {trips.map((trip) => (
    <item id={`trip-${trip.id}`} title={trip.name} subtitle={trip.dates}
      get={`/trips/${trip.id}`} open="push" loading-title={trip.name} />
  ))}
</list>

app.get("/trips", () => reply(<TripsScreen trips={store.trips} />, { groups: ["trips"] }));
```

`loading-title` is on screen while the next one loads. Set the group on every screen that shows
trips. Give an empty list an `<empty>` instead of a `<list>`.

## A form in a sheet

The buttons are in the toolbar, outside the form, so `submit` names the form.

```tsx
<screen title="New trip">
  <toolbar>
    <button placement="cancel" label="Cancel" close="sheet" />
    <button placement="confirm" label="Add" submit="new-trip" />
  </toolbar>
  <form id="new-trip" post="/trips">
    <list><text-field name="name" label="Name" value={name} error={error} /></list>
  </form>
</screen>

app.post("/trips", ({ form }) => {
  const name = form.get("name")?.trim() ?? "";
  if (!name) return reply(<NewTripScreen name={name} error="Give it a name." />, { status: 422 });
  store.add(name);
  return reply(undefined, { invalidates: ["trips"], close: "sheet" });
});
```

A `<screen>` that comes back to a control without `open` replaces the sender's screen in place.
That is what shows the mistakes.

To go straight to the new thing, add ``open: `push /trips/${trip.id}` `` to the reply. The order is
always close, then tab, then open.

``open: `browser ${url}` `` leaves the app instead, for an address that the server first has to ask for.

## A button that changes itself

```tsx
const Favorite = ({ trip }) => (
  <button id="favorite" placement="primary" icon={trip.favorite ? "heart-filled" : "heart"}
    label={trip.favorite ? "Remove from favorites" : "Add to favorites"}
    post={`/trips/${trip.id}/favorite`} target="this" />
);

app.post("/trips/:id/favorite", ({ params }) => {
  const trip = store.toggle(params.id);
  return reply(<Favorite trip={trip} />, { invalidates: ["trips"] });
});
```

## Change something elsewhere, such as a badge

An `<update>` reaches every live screen, not only the visible one. `#tab-<id>` is a tab.

```tsx
<response>
  <update target="#tab-inbox" badge={unread || ""} />
  <update target="#bag" badge={count || ""} />
</response>
```

An update with attributes and no children sets them, and an empty value removes one. The control
that got this needs no `target`.

## A checklist, with a total that follows

One tap changes three things: the row, a summary on the same screen, and the tab's badge. The
row is the fragment for `target="this"`, and the others are updates beside it.

```tsx
const ThingRow = ({ thing }) => (
  <item id={`thing-${thing.id}`} title={thing.name} icon={thing.isPacked ? "check" : "add"} target="this"
    {...(thing.isPacked ? { delete: `/things/${thing.id}/packed` } : { put: `/things/${thing.id}/packed` })} />
);

const Ticked = ({ trip, thing }) => (
  <response>
    <ThingRow thing={thing} />
    <update target="#summary"><Summary trip={trip} /></update>   {/* also has id="summary" */}
    <update target="#tab-trips" badge={trip.unpacked || ""} />
  </response>
);
```

Two requests that each say what the result is, not one that flips it: a repeated tap then does
no harm. For a real checkbox, register a component, not an input: the server owns the tick.

## Add to a list

Put the text field in a sheet, as in the form above. A field and a button side by side in a `row`
don't fit on every client.

## Delete, with a question or a swipe

```tsx
<button placement="secondary" label="Delete" icon="trash" role="destructive"
  delete={`/trips/${trip.id}?close`} confirm="Delete this trip?" />
```

`confirm-title` and `confirm-label` make a fuller question. To say what happened afterwards, or why it was refused, add
`message: { text: "Trip deleted", tone: "success" }` to the reply. It outlives the screen.
Add `haptic: "success"` (or `"warning"`, `"error"`) or `sound: "paid"`, a sound the app has registered, only on top of
something that can be seen.

Inside an `<item>`, the same button goes in `<swipe-actions>`, usually without `confirm`. From
the trip's own screen the reply also needs `close: "screen"`, since that screen is about
something gone.

## Search

```tsx
<screen title="Trips">
  <search name="q" placeholder="Find a trip" get="/trips/results" target="#trips" />
  <TripList trips={trips} />        {/* a <list id="trips"> */}
</screen>

app.get("/trips/results", ({ query }) => <TripList trips={store.search(query.get("q") ?? "")} />);
```

The client waits for a pause in typing and ignores answers that come too late. Always return the
same id, also when nothing matches: `<list id="trips"><empty title="No trips found" /></list>`.

## A setting that saves itself

```tsx
<toggle name="alerts" label="Alerts" value={settings.alerts} post="/settings" />
```

It sends `alerts=true` or `false` as soon as it changes. Answer with `reply(undefined)`. If saving
fails, the user sees an error and the toggle stays where they put it until the next refresh.

## Something that changes over time

```tsx
{order.isDone ? <Status order={order} /> : (
  <column id="status" get={`/orders/${order.id}/status`} trigger="every 5s" target="this">…</column>
)}
```

It asks only while its screen is visible. End it by answering without the `trigger`.

## Load the slow part later

```tsx
<column id="weather" get="/weather" trigger="appear" target="this"><progress /></column>
```

## Times and languages

```tsx
app.get("/trips/:id", ({ params, device }) => {
  const format = new Intl.DateTimeFormat(device.languages, { dateStyle: "medium", timeStyle: "short", timeZone: device.timeZone });
  return <TripScreen trip={store.trip(params.id)} format={format} />;
});
```

`device` also has the `platform`, `version` and `build`, and any of them can be undefined. For a screen that makes
people update the app, see "Making people update" in the protocol.

What the client says by itself, such as that the server can't be reached, is English until the app passes `words` to
`HyperView`, or to `mount` on the web. [This guide](https://github.com/mtwichel/hyper_native/blob/main/docs/words.md) lists them all.

## A link that opens a screen

Every screen's URL works as a link, on the web at once. Two attributes say where it goes: `<screen tab="orders">` for the tab
it belongs to, and `<app start="/welcome">` for where to begin without a link. For links that open the installed
iOS or Android app, follow [this guide](https://github.com/mtwichel/hyper_native/blob/main/docs/links.md).

## Notifications

`<app push="/devices">` takes the tokens, and `<button label="Notify me" ask="push" />` asks for permission. Show it only if
`device.canPush`. When someone signs out, forget `device.pushToken`. The apps need a push library: follow
[this guide](https://github.com/mtwichel/hyper_native/blob/main/docs/push.md).

## Payments

Never build card fields out of `text-field`. Register a component that opens the payment service's own sheet, let the server decide
the amount, and accept an order only after asking the service. Digital goods may need the app store's own payments. Follow
[this guide](https://github.com/mtwichel/hyper_native/blob/main/docs/payments.md).

## Where the user is

`<button label="Shops near me" get="/shops/near" ask="location" target="#shops" />` asks the user, and gives the route
`location`: `{ permission: "granted", latitude, longitude, accuracy }`, or a `permission` of `denied` or `unavailable`, and undefined from an older
app. Answer those with another way, such as a field for the city. It is about a kilometer exact. Use `precise-location` only if that isn't enough. Never put
it in an address, a redirect or a log, and not with a `get` that opens a screen. The apps need
[settings for it](https://github.com/mtwichel/hyper_native/blob/main/docs/location.md).

## Reminders

For a time that is known now, the device can remind the user without push:
`<button label="Remind me" post="/matches/7/reminder" remind="match-7" remind-at={start.toISOString()} remind-title="Kick-off" remind-open="/matches/7" />`.
Show it only if `device.canRemind`, which is false in a browser. The route gets `reminder`: `granted`, or `denied` or `unavailable`, which
the screen should then say. The same id replaces it, `forget="match-7"` on another control removes it, and signing out removes all. The apps need
[some settings](https://github.com/mtwichel/hyper_native/blob/main/docs/reminders.md).

## When something breaks

`onError` decides what the user sees when a handler, a middleware or `auth.user` throws, such as when a backend is
down. Without it, the app can only say that something went wrong.

```tsx
const app = new HyperServer({
  onError: (error, { headers }) => {
    const status = error instanceof BackendDown ? 503 : 500;
    // A tap that failed keeps its screen, and the app shows its own message.
    if (headers["hyper-request"] !== "screen") return reply(undefined, { status });
    return reply(<FailedScreen isDown={status === 503} />, { status });
  },
});
```

Only answer with a `<screen>` when `hyper-request` is `screen`. For a tap it would replace the screen, with what
the user typed, and the shell needs an `<app>`. For a failure keep a status of 500 or more: it is logged, and a screen
with `cache` then shows its copy instead. A mistake in a form is not an error: answer it with 422.

It can also answer an ordinary refusal that is thrown deep inside, such as "You can't leave a trip you run". With
a status below 500 the log stays clean. To log it anyway, call `console.error(error)` first:

```tsx
onError: (error) => {
  if (error instanceof Refusal) return reply(undefined, { status: 409, message: { text: error.message, tone: "danger" } });
},
```

## Something that is gone

`notFound` answers every address without a route, and each route that returns `notFound()`. Use it for someone else's things
too. A new app has one from the start:

```tsx
const app = new HyperServer({
  notFound: ({ headers }) =>
    headers["hyper-request"] === "fragment" ? reply(undefined, { message: "That's gone." }) : <views.NotFound />,
});

return trip ? <TripScreen trip={trip} /> : notFound();   // from "hyper-native"
```

Something with `trigger="every 5s"` would show that message again and again. In its route, answer with the screen instead.

## A component that loads its own data

A component may be `async`. Use it like any other, anywhere in the markup. Never name a prop `key`, async or not:
JSX keeps that name for itself, so the component wouldn't get it, and using it is a type error.

```tsx
const Weather = async ({ place }: { place: string }) => {
  const { summary } = await forecast(place);
  return <text tone="secondary">{summary}</text>;
};

<list>{trips.map((trip) => <section header={trip.name}><Weather place={trip.place} /></section>)}</list>
```

Those next to each other load at the same time, and stay in order. One inside another's markup starts
when that one has loaded. The answer waits for all of them, so for something slow use `trigger="appear"`
as above. If one throws, the whole answer is an error, as if the handler threw. A component can't set
the status, so look up in the route what may not exist, and return `notFound()` there.

Outside a route, such as in a test, `await markup.render()` gives the XML. `markup.xml` is only for
markup with nothing async in it.

## An app with many features

Give each feature a folder with its markup, its routes and its data, and one function that adds the routes:

```
server/src/
  app.tsx              creates the server, and adds every feature
  shared/views.tsx     what the whole app shows, such as NotFound
  trips/routes.tsx     addTrips(app, store)
  trips/views.tsx      TripsScreen, TripScreen, TripRow
  trips/store.ts
  packing/…
```

```tsx
// trips/views.tsx
export const TripScreen = async ({ store, trip }: { store: Store; trip: Trip }) => (
  <screen title={trip.name}>
    <list>
      {(await store.trips.days(trip.id)).map((day) => <item title={day.title} />)}
      <PackingSection store={store} tripId={trip.id} />   {/* async, from packing/views.tsx */}
    </list>
  </screen>
);

// trips/routes.tsx
export function addTrips(app: HyperServer<User>, store: Store) {
  app.get("/trips/:id", async ({ params, user }) => {
    const trip = await store.trips.find(params.id, user.id);
    if (!trip) return notFound();
    return reply(<TripScreen store={store} trip={trip} />, { groups: [`trip-${trip.id}`, "packing"] });
  });
}

// app.tsx
export function createApp(store: Store) {
  const app = new HyperServer<User>({ auth, onError, notFound: () => <NotFound /> });
  app.get("/", () => <Shell />);
  addTrips(app, store);
  addPacking(app, store);
  return app;
}
```

- Start a feature's addresses, ids and cache groups with its name, so that two never collide. The first
  route that matches wins, in the order they were added.
- A feature may use another's components, but not its routes. A screen that shows another feature's data
  is also in that feature's group, as `packing` above.
- `app.public` works in these functions too, for a feature with routes that need no user.

## The wrong way, and the right way

| Wrong | Right |
| --- | --- |
| A `get` that changes data | `post`, `put`, `patch` or `delete` |
| `target` and `open` on one control | One of them |
| A `<menu>` in `placement="secondary"` | Several `secondary` buttons, which become a menu |
| `status: 200` for a form with a mistake | `422`, so nothing counts as changed |
| Returning the whole screen to change one row | A fragment with a `target` |
| Hiding a feature from someone only in the view | Also refusing it in the route |
| A redirect with 302 after a `post` | `open` in the reply, or 303 |
