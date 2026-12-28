# The protocol

Status: draft 0. "hyper_native" is a working name.

A server answers HTTP requests with XML. A native client turns that XML into real
native components, and sends the next request when the user acts. The client knows
components and navigation. It never knows what the app is about.

## The one idea

A **control** is any element that, on some *event*, sends some *request*, and puts the
response *somewhere*. This is the definition of a hypermedia control that htmx is built
on, from Gross and Revelle's
[paper](https://hypermedia.cs.montana.edu/papers/preserving-restful.pdf).

On the web, "somewhere" means a place in the page. A native app has a second kind of
place: a new screen on a stack, or a sheet. So every control says one of two things:

| | Attribute | The response is |
| --- | --- | --- |
| **Navigate** | `open="push"` | a new screen, placed in the navigation structure |
| **Swap** | `target="#id"` | a fragment, placed in the current screen |

```xml
<drink-card name="Latte" get="/menu/latte" open="push"/>
<button label="Load more" get="/orders?page=2" target="#orders" swap="append"/>
```

## Documents

The root element of a response says what it is.

| Root | Meaning |
| --- | --- |
| `<app>` | The shell: tabs, or a single stack. Fetched once, at launch. |
| `<screen>` | One full screen. |
| `<response>` | A fragment plus any number of `<update>`s. |
| `<update>` | One out-of-band change. |
| anything else | A bare fragment, for the control's own `target`. |

### The shell

```xml
<app>
  <tab id="menu" title="Menu" icon="cup" href="/menu"/>
  <tab id="orders" title="Orders" icon="receipt" href="/orders" badge="1"/>
</app>
```

Each tab owns a stack whose first screen is its `href`, loaded when the tab is first
shown. For an app with no tabs, use `<app href="/home"/>`.

### A screen

```xml
<screen title="Menu" title-display="large">
  <toolbar>
    <button placement="primary" icon="bag" label="Bag" get="/bag" open="sheet"/>
  </toolbar>
  <search name="q" placeholder="Find a drink" get="/menu/results" target="#results"/>
  <list id="results">...</list>
</screen>
```

`<toolbar>` and `<search>` belong to the native navigation bar. Everything else is
content. Toolbar items take a `placement`, which says what the item is for, not where it
goes: `primary`, `secondary`, `cancel`, `confirm`, `leading`, `bottom` or `title`.

Because a placement is only a purpose, each platform draws it its own way:

| | iOS | Android |
| --- | --- | --- |
| `cancel` | A text button | An X, unless the button has its own icon |
| `secondary` | A "more" menu | An overflow menu |
| `bottom` | A bottom toolbar, which hides the tab bar | One `style="primary"` button floats. Anything else gets a bottom bar. |

The Flutter client looks like the Android column on both systems, except that `cancel` is a
text button on iOS.

Don't put a `<menu>` in `secondary`, since that is already a menu.

A screen may have any number of toolbars, and ids work inside them, so a fragment can
replace one toolbar button.

## Controls

| Attribute | Meaning |
| --- | --- |
| `get` `post` `put` `patch` `delete` | The method and URL. One per element. |
| `open` | `push`, `sheet`, `cover` (full screen), `replace` (this screen), `browser` |
| `target` | `#id` in the same screen, or `this` |
| `swap` | `outer` (default), `inner`, `append`, `prepend`, `before`, `after`, `delete`, `none` |
| `trigger` | When to send. See below. |
| `confirm` | Ask this question first, in a native dialog. |
| `loading-title` | Title for a pushed screen until it arrives. |
| `close` | `screen`, `sheet` or `root`: go back with no request at all. |

A `get` with neither `open` nor `target` pushes. Any other method with neither lets the
response decide, using updates and headers.

**Nothing is inherited.** An element's behavior is written on that element. Attribute
inheritance is the most common complaint about htmx, and htmx 4 made it opt-in.

**Swaps replace the whole target by default**, unlike htmx's `innerHTML`.

### Triggers

| `trigger` | Fires |
| --- | --- |
| `tap` | The default for most components. |
| `change` | When an input's value changes. The default for inputs and `<search>`. |
| `appear` | When the element first scrolls into view. Lazy loading, infinite scroll. |
| `every 5s` | Repeatedly, while its screen is the visible one. |

### Overlapping requests

- A control ignores taps while its own request is running.
- A newer `change` request cancels the older one from the same control.
- Different controls never wait for each other. Responses apply in the order they arrive.

## Forms

```xml
<form id="customise" post="/bag">
  <picker name="size" label="Size" value="m">
    <option value="s" label="Small"/>
    <option value="m" label="Medium"/>
  </picker>
</form>
```

Native inputs hold the user's draft, as HTML inputs do. A form sends every named input
inside it, URL-encoded. `<button submit="customise"/>` submits a form from anywhere on the
screen, which is what a toolbar's Save button needs. `submit` with no value submits the
form around it.

An input with its own request, such as a toggle that saves at once, sends just its own name
and value.

When markup is swapped in, the server's `value` replaces the draft. A background refresh
keeps drafts, so nobody loses typing because another screen changed something. The exception is
an input that saves itself with its own `post`, `put` or `patch`: once that request has ended,
a refresh shows what the server has.

A failed form is an ordinary response: status 422 with a `<screen>` or fragment that shows
the errors. The client applies markup whatever its status code.

## Where a response goes

1. **`<update>`s apply everywhere.** A web page is alone; a native app keeps every screen
   in the stack alive. So `<update target="#bag-button">` changes that id in *every* live
   screen, in every tab and under every sheet, and in the shell. Ids that aren't on any
   live screen are skipped silently.
2. **A `<screen>`** goes where `open` said. With no `open`, it replaces the screen that
   sent the request, in place.
3. **Any other element** goes to the control's `target`.

```xml
<response>
  <order-progress id="progress" step="2"/>          <!-- the control's target -->
  <update target="#tab-orders" badge="2"/>          <!-- attributes only -->
  <update target="#recent" swap="prepend">...</update>
</response>
```

An `<update>` with no children sets the other attributes it carries on the target. Tabs
can be targeted as `#tab-` plus their id.

## Navigation from the server

A link says how it opens. The response can then move the user, using headers:

| Header | Effect |
| --- | --- |
| `Nav-Close: screen` | Pop the screen that sent the request. In a sheet's first screen, dismisses the sheet. |
| `Nav-Close: sheet` | Dismiss the whole sheet that sent the request. |
| `Nav-Close: root` | Pop to the first screen, dismissing any sheets. |
| `Nav-Tab: orders` | Switch to a tab. |
| `Nav-Open: push /orders/7` | Then open a URL, in any `open` style. |

They always run in that order: updates, close, tab, open. "Place order" in a sheet can
therefore dismiss the sheet, switch to Orders and push the new order in one response.

### Back

Going back is the client's job, and needs no request unless the screen it reveals is out of
date. Android's back button and back gesture do the first of these that applies: pop a
screen, dismiss the sheet, return to the first tab, leave the app. On iOS the same comes
from swiping, the back button and the tab bar.

The server never has to know what is on the user's screen. Closing something that has
already gone does nothing.

### Reopening

A phone often ends an app in the background, and users expect to return to where they were.
The client saves the selected tab, every stack and sheet as URLs, and input that was not sent
yet. It saves no content, so the server needs to do nothing: screens load again as the user
sees them.

- A tab's first screen comes from the new `<app>`, not from what was saved. A tab that the
  server no longer lists is dropped.
- Input goes back to the field with the same form id and `name`.
- A `kind="password"` field is never saved, and neither is an input that sends itself with
  anything but `get`, since the server already has it.
- Closing the app on purpose, by swiping it away, clears what was saved.
- A saved URL may lead to something that has gone. Answer with a `<screen>` that says so.

HTTP redirects work as usual. A screen's URL is the last one in the chain. After anything but
a `get`, redirect with 303: the Flutter client does not follow a 301 or 302 there.

## Staleness, and later caching

A screen two levels down the stack is out of date once the user edits something above it.
The standard [HTTP cache groups](https://www.rfc-editor.org/rfc/rfc9875.html) headers
describe exactly this:

```
GET /orders      ->  Cache-Groups: "orders"
POST /orders     ->  Cache-Group-Invalidation: "orders"
```

Live screens in an invalidated group are fetched again: at once if visible, otherwise when
the user returns to them. As in the RFC, invalidation counts only on unsafe methods.

Use `<update>` when the server knows the new markup and wants it on screen now. Use groups
when it only knows that something changed.

The on-device cache is not built yet. The plan is to follow HTTP: `Cache-Control`,
`ETag`, `stale-while-revalidate` to show the last copy at once, `stale-if-error` to work
offline, these same groups to invalidate, and a cache file shipped inside the app so the
first launch needs no network.

## Components

Built-in components and registered ones are the same thing: a tag, and a native view
registered for it. The `core` catalog has these.

- **Layout**: `column` `row` `list` `section` `spacer` `divider`
- **Content**: `text` `icon` `image` `item` `badge` `progress` `empty`
- **Actions**: `button` `menu` `swipe-actions`
- **Input**: `form` `text-field` `toggle` `picker` `stepper`

`swipe-actions` can hold several buttons. The SwiftUI client shows them all. In the
other two, a full swipe runs the first one for that edge, and the rest are only in the screen
reader's menu. If an action
matters, offer it somewhere else too.

Icons are names such as `bag`, which each client maps to its platform's own.

A registered component gets attributes, children and one function that runs its control. It
must not make requests itself, and only presents: what is on the menu stays on the server.

### Unknown components

An old app will meet a newer server. The client renders a `<fallback>` child if there is
one. If not, it shows a visible placeholder in debug builds and nothing in release.

```xml
<order-map order="7">
  <fallback><text>Your order is on Pine Street.</text></fallback>
</order-map>
```

## What the client sends

| Header | Example |
| --- | --- |
| `Accept` | `application/vnd.hyper+xml` |
| `Hyper-Request` | `app`, `screen` or `fragment` |
| `Hyper-Platform` | `ios` or `android`: the system, whichever client runs on it |
| `Hyper-Catalogs` | `core/1, coffee/1` |

One response should work everywhere. A server that wants to tailor one reads these, and
must then list what it read in `Vary`.

## Security

- Requests go only to the app's own origin. Any other URL opens only with
  `open="browser"`. Images may come from anywhere.
- Only registered tags are ever created, and attributes are data, never code.
- Servers must escape user content. The TypeScript server always does.

## Known limits

- High-frequency input, such as drawing or dragging, belongs inside a registered component.
- Every action costs a round trip.
- After reopening, lists start at their top. Only the Compose client also tries to keep the
  scroll position.
- Not designed yet: deep links from outside the app, animation hints, server push, uploads
  and the cache above.
