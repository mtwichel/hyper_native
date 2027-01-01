---
title: The protocol
---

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
| `<theme>` | [Colors](#the-theme) that replace the app's own. |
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

Every tab needs an `id` of its own and an `href` on this server. Any other is left out, and of two with the same
`id` only the first is shown.

The tabs are at the bottom of a phone and at the side of a large window: in a sidebar on an iPad, a Mac and a page of
800 px or wider, and in a navigation rail on Android and in Flutter, from 600 dp wide and 480 dp high. Folding, turning or resizing
the window keeps the tab, the stacks and what the user has typed. `title`, `icon` and `badge` show in both places.

The first tab is the one that shows. To begin somewhere else, such as with a welcome after signing in, name
the screen: `<app start="/welcome">`. It opens as [an address](#opening-an-address) does. It is left out when
there is something better to show: an address that was opened, or the place that the user returns to.

### Something that stays

An `<app>` can have one place beside its tabs for something that stays while the user moves around, such as a player
or an order on its way. It works as [a place for later](#a-place-for-later): it draws only what is in it, and takes no room while it is empty.

```xml
<app>
  <tab id="menu" title="Menu" icon="cup" href="/menu"/>
  <accessory id="now"/>
</app>

<update target="#now" swap="inner"><player song="Blue in Green" get="/playing" open="sheet"/></update>
<update target="#now" swap="inner"/>              <!-- empty again -->
```

It is above the tabs on a phone, and at the bottom of the screen beside them in a large window. An app without tabs has it
at the bottom. Each element is as wide as that, with no margins around it, so one that needs them goes in a `<column padding="16">`.

- **It keeps its state** through pushes, other tabs and other window sizes, since it is in none of the screens. A component of the app's own
  is a good fit. Give it an `id`, and an `<update>` that changes it keeps its state too.
- **Its controls work as if they were on the visible screen**: that is where a `push` goes, what `close` closes, and where a question or an
  error shows. A `target` finds what is in the accessory itself. Addresses are relative to the `<app>`.
- It is not in sheets and covers, which lie over it.
- **An `<app>` that replaces the shell replaces it too**, so signing in or out clears it. Whatever belongs in it from the start, the
  `<app>` says: `<accessory id="now">…</accessory>`. That is also how it returns when the app opens again.
- Fill it with `inner`, `append` or `prepend`. Only the first `<accessory>` counts.

A client from before this leaves it out, so there should be another way to what is in it.

### The theme

An app is built with a look of its own. The server can change its colors without a new build, as a page
does with a style sheet. The shell says where they are:

```xml
<app theme="/theme">...</app>
```

```xml
<theme>
  <color name="accent" value="#7b4f2e" dark="#f0bd95"/>
  <color name="background" value="#f7f2ee" dark="#171310"/>
</theme>
```

| `name` | Colors |
| --- | --- |
| `accent` | Buttons, links, and `tone="accent"` |
| `background` | What is behind every screen |
| `row` | What is behind a row of a list |
| `secondary` `success` `warning` `danger` | The `tone` of that name |
| `bar` | What is behind the title and buttons at the top, and behind the tabs |
| `on-bar` | The title, buttons and tabs in those bars |

`value` and `dark` are `#rrggbb`, and `dark` is for dark mode. Without it, `value` counts in both.

- **What is left out stays as the app was built.** So does a color that can't be read, and a client ignores a name it doesn't know.
- The client asks at every launch, and whenever an `<app>` replaces the shell. It never waits for the answer: the app shows
  in the colors it has, and changes when the new ones arrive.
- It saves the last theme, and the next launch begins with that, also without a connection. This is not one of the
  [copies](#the-on-device-cache): `Cache-Control` doesn't matter, and signing out doesn't delete it. With an
  `ETag` the server can answer 304. The web client saves it too, but the Flutter one in a browser does not.
- **A new theme replaces the last one whole.** The two are not merged, so one that no longer names `accent` gives the app its own accent back.
- An `<app>` without `theme` drops the saved one. So name it in every `<app>`, also the one that leads to signing in, and let
  someone who is not signed in ask for it.
- If the answer is an error or not a `<theme>`, the last theme stays.
- The address must be on this server.
- With a `bar` but no `on-bar`, what is on the bar is black or white, whichever is easier to read. An `on-bar` that was built into the app doesn't count then.

Text on a `background` or `row` keeps the system's color, black or white by the mode, so choose ones it can be read on.
Compose and Flutter also derive what Material pairs with `accent` and `danger`, such as the text on a filled button. Fonts
stay in the app.

A client from before this shows its own colors.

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
goes: `primary`, `secondary`, `cancel`, `confirm`, `leading`, `bottom`, `floating`, `pinned` or `title`.

Because a placement is only a purpose, each platform draws it its own way:

| | iOS | Android | Web |
| --- | --- | --- | --- |
| `cancel` | A text button | An X, unless the button has its own icon | A text button |
| `secondary` | A "more" menu | An overflow menu | A "more" menu |
| `bottom` | A bottom toolbar | One `style="primary"` button floats. Anything else gets a bottom bar. | A bottom bar |

The Flutter client looks like the Android column on both systems, except that `cancel` is a
text button on iOS.

On a Mac, SwiftUI puts a screen's buttons in the window's toolbar and a sheet's at its bottom. A sheet without
a `cancel` button or one that closes it gets a Close button, since it can't be swiped away. The actions of a swipe are in the
menu of a right-click. ⌘R asks for the screen again, and ⌘[ goes back.
Closing the window or quitting asks nothing about unsaved changes.

`bottom` differs the most:

- **iOS** draws buttons of their own size in the middle of the toolbar, also with `style="primary"`, which only
  fills them with color. The toolbar takes the place of the tab bar for as long as the screen shows.
- **On a Mac** there is a bar below the content, with buttons of their own size at its end.
- **Android** and **Flutter** draw one lone `style="primary"` button as a floating one in the corner. Otherwise there
  is a bar as wide as the screen, with text and icon buttons from its start, whatever their `style`. The tabs
  stay below it, or beside both.
- **The web** has a bar as wide as the screen, in which a `style="primary"` button takes all the room that is
  left. The tabs stay too.

For a main action that is always in reach together with the tabs, use `floating` or `pinned` instead:

```xml
<toolbar>
  <button placement="pinned" label="Checkout" badge="3" submit="bag"/>
</toolbar>
```

| | `floating` | `pinned` |
| --- | --- | --- |
| **iOS** and **Mac** | A capsule in the corner | A button as wide as the screen, on the color of the page |
| **Android** and **Flutter** | An extended floating button in the corner | A button as wide as the screen, on the color of the page |
| **Web** | A round button in the corner | A button as wide as the content |

Both are above the tab bar, which stays, and above a `bottom` bar. When the keyboard opens they move up with it. The content
scrolls under them, and its end can always be scrolled out from there. They look like a `primary` button
unless they have `style="secondary"`, and take whatever a `<button>` does: an `icon`, a `badge`, `role="destructive"`,
`disabled`, or a `submit` for a form of the screen. More than one are above each other. Only a `<button>` goes there.

A client from before these placements shows no such button, so give an app that is already out another way to do the same.

Don't put a `<menu>` in `secondary`, since that is already a menu.

A screen may have any number of toolbars, and ids work inside them, so a fragment can
replace one toolbar button.

#### A screen without its bar, or with a picture behind it

```xml
<screen title="Lisbon" bar="overlay">
  <image src="/lisbon.jpg" ratio="1.33" label="Lisbon"/>
  <text>Six days in May</text>
</screen>
```

- `bar="hidden"` draws no bar. The `title` still names the screen, but the toolbar, except its `bottom`, and a
  `<search>` don't show. Going back is the system's: the swipe from the edge on iOS, the back button or gesture on
  Android, the browser's own on the web. Put a button with `close="screen"` in the content too, for whoever can't
  swipe.
- `bar="overlay"` puts the bar on the `<image>` that the screen begins with. Its buttons have something behind them, so
  they can be read on any picture. The title and the background of the bar come once the picture has scrolled away. A
  screen that begins with anything else, or has a `<search>`, keeps a normal bar.

With both, an `<image>` that is the first thing in the content goes up to the top of the display and out to its sides.
Nothing else does: it stays below the bar, or else the status bar. `title-display="large"` does nothing above such a picture.

In a sheet, the picture goes up to the top of the sheet. A sheet without a bar has no Close button, but can still
be swiped down, or closed with Escape on the web. A `cover` can't be swiped, so it needs a button of its own. On a Mac,
the bar is part of the window, so both draw the screen as without `bar`. So does a client from before this.

#### A list, and what is around it

A `<list>` scrolls with its screen. What is before and after it in the `<screen>`, such as the header of a profile,
is part of the same scrolling. It is not drawn as rows, and has the same margins as the list, so it needs none
of its own. The same margins hold beside an `<empty>`, which often takes a list's place.

```xml
<screen title="Zoe">
  <column align="center"><text style="title">Zoe</text><text>12 trips</text></column>
  <list id="trips">...</list>
  <text style="caption">Since 2024</text>
</screen>
```

The list must be a child of the `<screen>`, or of a `<form>` or `<slot>` that is one itself. There may be several.
The native clients then draw only the rows in view, however many there are. Anywhere else, such as in a
`<column>`, they draw every row at once and without swipe actions on iOS, and all clients warn in the log of a
debug build.

A swap that adds the first list of a screen, or takes away the last one, leaves the rest of the screen alone: a video
beside it plays on, and the scroll position stays. In SwiftUI and Compose, what is below the screen's edge is drawn
when it first comes into view, with or without a list, and stays from then on.

`style="plain"` draws the rows as wide as the screen, with a line between them and no cards around them, as for a menu
or messages:

```xml
<list style="plain">
  <section header="Coffee"><item title="Latte"/><item title="Mocha"/></section>
</list>
```

| | Without a style | `plain` |
| --- | --- | --- |
| **iOS** | Inset groups with round corners | From edge to edge, on the color of the page unless the theme has a `row` |
| **Mac** | Rows on the page, with a line between them | The same |
| **Android** and **Flutter** | Inset groups with round corners and small gaps | From edge to edge, with lines, in the color of a row |
| **Web** | Cards with round corners | As wide as the content, with lines, in the color of a row |

Everything else is the same: headers, footers, swipes, refreshing, and drawing only the rows in view. Headers scroll
away with their rows. What is beside a plain list goes from edge to edge too, so give text there a `padding`. A screen
draws all its lists alike, so they are plain only if every one of them is. A grid beside them keeps its margins. A client from before this ignores the style.

#### A grid

A `<grid>` has cards in as many columns as fit. All that is said above of a list holds for it too: where it can be, its margins and those
of what is beside it, and that the native clients draw only what is in view.

```xml
<screen title="Shop">
  <grid id="products" min-item-width="150">
    <card get="/products/1"><image src="/cup.jpg"/><text>Cup</text></card>
    <card get="/products/2"><image src="/jug.jpg"/><text>Jug</text></card>
    <card get="/products?page=2" trigger="appear" target="this"><progress/></card>
  </grid>
</screen>
```

No card is narrower than `min-item-width`, 160 by default, unless the screen is, and they share the width evenly. In the native clients that
grows with the user's text size, so large text gets fewer and wider columns. In a browser, zooming does the same.
More cards come as in a list: with a last card that is replaced once it appears, as here, or with `target="#products"`
and `swap="append"` on it. A client from before this shows only its `<fallback>`, which can be a list.
An app with a `grid` component of its own keeps that, drawn as any other component.

#### Collapsible sections

With `collapsible="true"`, a tap on the `header` of a `<section>` opens and closes it, with no request. It starts closed, or open with
`expanded="true"`. Without a header, it is always open.

```xml
<section id="extra" header="More options" collapsible="true">
  <text-field name="note" label="Note"/>
</section>
```

What the user opened or closed stays so when a swap or refresh brings the same section, which is one with the same `id`, or without
an `id` the same `header`. So give sections with the same header an `id`. It lasts as long as the screen, but not when
the app is closed.

A form also sends the inputs in a closed section. A section opens when an input in it gets an `error`, so
the user sees it. A closed one draws nothing of what is in it, so a `trigger="appear"` in there waits until it is opened.
A client from before this always shows the section open.

## Controls

| Attribute | Meaning |
| --- | --- |
| `get` `post` `put` `patch` `delete` | The method and URL. One per element. |
| `open` | `push`, `sheet`, `cover` (full screen), `replace` (this screen), `browser` ([outside the app](#leaving-the-app)), `auth` ([to sign in](#signing-in-on-a-page)) |
| `target` | `#id` in the same screen, or `this` |
| `swap` | `outer` (default), `inner`, `append`, `prepend`, `before`, `after`, `delete`, `none` |
| `trigger` | When to send. See below. |
| `confirm` | Ask this question first, in a native dialog. See below. |
| `loading-title` | Title for a pushed screen until it arrives. |
| `close` | `screen`, `sheet` or `root`: go back with no request at all. |
| `guard` | `screen`, `sheet` or `root`: ask about [unsaved changes](#unsaved-changes) before the request, whose answer may close that. |
| `include` | `form`: send every value of the [form](#forms) around this element. |
| `share` `copy` | Give this text to the system's share sheet, or to the clipboard, with no request at all. |
| `share-url` `share-subject` | An address to share with that text or alone, and a subject for it. See [below](#sharing-and-copying). |
| `ask` | `push`: ask for permission to show [notifications](#notifications), with no request of its own. `location` or `precise-location`: send [where the user is](#where-the-user-is) with the request. |
| `remind`, `forget` | Set or remove a [reminder](#reminders) on the device, with the request. |
| `disabled` | `true`: it does nothing for now. See [below](#turning-something-off). |

A `get` with neither `open` nor `target` pushes. Any other method with neither lets the
response decide, using updates and headers.

**Nothing is inherited.** An element's behavior is written on that element. Attribute
inheritance is the most common complaint about htmx, and htmx 4 made it opt-in.

**Swaps replace the whole target by default**, unlike htmx's `innerHTML`.

### Turning something off

`disabled="true"` works on every control and every input. The element looks disabled, a screen reader says so, and
it sends nothing, however it would be run: by a tap, the keyboard, a change, a timer or a swipe. That goes for the
app's own components too. An `<update>` can turn it off and on, also while a question is open or a change waits to
be sent.

- It says nothing about what is inside the element. A control in a disabled `card` still works.
- A disabled button does not send its form. A disabled `form` is not sent by any button.
- **The value of a disabled input is not sent**, as in HTML. Put a `<hidden>` with the same name next to it if the
  server needs it.
- An element with `trigger="appear"` sends its request once it is no longer disabled.

It is there for the user, not for safety: check on the server that they may do what they ask for.

### Asking first

```xml
<button label="Remove" delete="/members/7" role="destructive"
        confirm-title="Remove Zoë?" confirm="She loses access at once." confirm-label="Remove Zoë"/>
```

`confirm` alone is the whole question. With a `confirm-title`, that is the question, and `confirm` is
the smaller text under it. `confirm-label` names the button that goes ahead, which is otherwise the control's own
`label`. A client from before these two shows only `confirm`, so write it to make sense alone.

### Signing in on a page

`open="auth"` opens a page in the system's browser for signing in, and comes back from it. It is for a
service's own sign-in page, or to connect an account there.

```
POST /sign-in/google  ->  204, Nav-Open: auth /sign-in/google/callback https://accounts.example.com/authorize?state=…
```

A control can do the same with `get` for the page, and `callback` for the path:
`<button label="Connect" get="https://…?state=…" open="auth" callback="/connected"/>`. The header is usually
better, since that answer can also set the cookie that the callback is checked against.

- The page opens in `ASWebAuthenticationSession` on iOS and in a Custom Tab on Android. On the web, the whole page
  goes there. It comes back to the app's own scheme, or on the web to the callback path itself.
- The client then sends `GET` to the callback path with the query it was given, exactly as it was. The
  answer counts like that to any control, and can be the `<app>`, a `<screen>`, updates or `Nav-` headers. It
  goes to the screen that the user left, and its `Cache-Group-Invalidation` counts too.
- If the user closes the page, the query is `cancelled=true`. They are back on the same screen. An error at
  the service has that service's own query, usually `error=…`. If the server fails to answer a
  `cancelled=true`, nobody is told.
- The page's address must be `http` or `https` and have a `state`. A callback whose `state` is another one, or that comes
  when no sign-in is open, is refused without a request. Each counts once, and a new sign-in ends the one before.
- The server has to check the `state` too, and should use PKCE. See [the guide](auth/browser.md).

A client from before this does nothing on such a control or header.

### Leaving the app

`open="browser"` hands an address to the system: a web page, or something another app is for.

```xml
<button label="Subscribe" get="webcal://example.com/team.ics" open="browser"/>
<button label="Write to us" get="mailto:help@example.com?subject=Order%207" open="browser"/>
```

`http` and `https` always work. Every other scheme has to be in the app's own list, so a server can't
reach for more than the app was built for:

| Client | |
| --- | --- |
| SwiftUI, Compose, Flutter | `HyperView(…, schemes: ["mailto", "webcal"])`, `schemes = setOf(…)`, `schemes: {…}` |
| Web | `mount(document.body, { registry, schemes: ["mailto", "webcal"] })` |

A scheme that isn't listed does nothing, and a debug build logs it. `javascript`, `data`, `vbscript`, `blob` and
`file` can't be listed, however they are spelled. If no app can open the address, the user is told. A
page in a browser can't know that, so there the message says "If nothing opened, …" when the user has not left it.

### Sharing and copying

```xml
<button label="Invite a friend" share="https://example.com/join/K7"/>
<item title="Code" detail="K7" copy="K7"/>
```

Both work on anything that can be tapped, menu entries too, and `confirm` still asks first. If `share` is one whole
`http` or `https` address, it is shared as a link. It is given to other apps as it is, so an address has to be
absolute. Where a browser can't share, the text is copied instead.

```xml
<button label="Invite" share="Come to lunch on Friday" share-url="/join/K7" share-subject="Lunch"/>
```

`share-url` is shared as a link next to the text, or alone without `share`. It is like any other address, so a relative one is on the same
server, but it can be on any `http` or `https` one. On Android, and where a browser copies it, it is a line after the text.
`share-subject` is for apps that have one, such as mail. A client from before these two shares only `share`, and does
nothing without it.

After copying, the user briefly sees "Copied". On Android 13 and later the system shows that itself. An old client
does nothing on such a control, so put what matters on the screen too.

### Triggers

| `trigger` | Fires |
| --- | --- |
| `tap` | The default for most components. |
| `change` | When an input's value changes. The default for inputs and `<search>`. On a form, when any of its inputs changes. |
| `appear` | When the element first scrolls into view. Lazy loading, infinite scroll. |
| `every 5s` | Repeatedly, while its screen is the visible one. |
| `after 20s` | Once, that long after the element arrived. See below. |

### After a time

This is for controls. To show the user the time that is left, use a [`<countdown>`](components/countdown.mdx), which follows the same rules.

```xml
<slot id="help" get="/checkout/help" trigger="after 20s" target="this"/>
```

Time counts from when the element arrived, wherever it is on the screen. The least is half a second.

- **It never runs unseen.** If its time is up while another screen or a sheet covers its screen, another tab shows, or the
  app is in the background, it waits. When the user returns it runs at once, still only once.
- If the element is replaced or removed first, or its screen is closed, it doesn't run.
- A new element starts from the beginning, also one with the same `id`, and so one that came with a refresh of its screen. An `<update>`
  that only sets attributes leaves the time as it is, unless it sets another `trigger`.
- After the app has been closed, the screen loads again, and so does the time.

Never rely on it for a rule, such as the end of an auction: the server has to check the time itself. A client from before this
sends nothing by itself, but takes it for a control without a `trigger`, which a tap runs. On a `slot`, as here, it does nothing at all.

### Overlapping requests

- A control ignores taps while its own request is running.
- A newer `change` request cancels the older one from the same control.
- Different controls never wait for each other. Responses apply in the order they arrive.

### Controls inside controls

A component with something to do can hold others: a row that opens a person can have an Accept button
in it. **The innermost control under the finger gets the tap**, and no other one does. A tap anywhere
else runs the outer one.

- Inputs and menus count as controls too, and so do a `link` in a `text`, an `image` with `zoom` and a
  `video` with controls.
- Each is busy by itself: only the control that was tapped shows that it is loading. A tap on one that is
  busy or disabled does nothing, rather than run the one around it.
- A screen reader and a keyboard reach each of them separately. On iOS and the web the outer one is then
  called by its `title` or `label`, or else by the text in it, so give a component of your own one of these.

This holds for elements that the client draws inside a component. What a registered component draws by
itself is one control, unless it handles its own taps.

### A place for later

A `<slot>` keeps a place for something that comes later, such as a warning or search results. It draws only
what is in it, as if that stood there by itself: nothing while it is empty, and in a list a row for each child.

```xml
<list>
  <slot id="warning"/>
  <item title="Milk"/>
</list>

<update target="#warning" swap="inner"><text tone="warning">The shop closes at 6.</text></update>
<update target="#warning" swap="inner"/>          <!-- empty again -->
```

Fill it with `swap="inner"`, `append` or `prepend`, which keep the slot for the next time. The default swap,
`outer`, replaces the slot as it does any other target. After that nothing has the id, unless the new content
is a `<slot>` with the same one. A slot has no look of its own, and no request except one [after a time](#after-a-time). A client from before it draws
nothing in its place, in a release build.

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

`<hidden name="version" value="7"/>` is sent with the form too, but takes no space. An `<update>` can change its
value. Hidden is not secret: users can read it, and change it before it is sent. Check it like anything
else they send.

A [disabled](#turning-something-off) input is not sent.

An input with its own request, such as a toggle that saves at once, sends just its own name
and value.

**A submit button** has `submit`, `confirm`, `loading-title`, and what makes up its look. The form says where to
send and where the answer goes. A button with its own `get`, `post`, `put`, `patch` or `delete` takes only the
values from the form: then its own `open`, `target` and `swap` count, and none of the form's. That is for
a form with two buttons. `trigger`, `close`, `guard` and `include` do nothing on a submit button.

### Files

```xml
<form post="/receipts">
  <file-field name="photo" label="Receipt" accept="image/*,application/pdf" max-size="5000000"/>
</form>
```

A `<file-field>` opens the device's own picker, for the photo library or for files. `accept` lists types and
endings, as in HTML, and `max-size` is in bytes. The client refuses a larger file at once, with a message. `value` is only
text to show before the user chooses, such as the name of the file that the server has.

A form with one is sent as `multipart/form-data`, whether a file was chosen or not. A field without a file is left
out. The file itself goes only with a request that submits the form or saves that one input. The requests
in the next section, and any `get`, have just its name. While it is sent, the input shows how far it is.

With `max-pixels="1200"`, an image whose longer side has more pixels is made that size on the device. That happens before
`max-size` is checked and before anything is sent.

- The picture is the right way up in its pixels, with nothing left to turn. What else the photo said, such as
  where it was taken, is gone.
- A PNG stays a PNG. Any other image becomes a JPEG, or a PNG if parts of it are transparent. The file's name and
  type change to match, such as from `photo.heic` to `photo.jpg`.
- A smaller image is sent as it is, and may still say where it was taken. So are a GIF, a file that isn't an image,
  and an image that the device can't read. Most browsers can't read HEIC. A Flutter app does this on Android, iOS and the web only.

A client from before this sends the photo at full size, so the server has to be ready for one.

The file stays chosen when an answer with an error, or a refresh, replaces the input. It is never
kept with unsent input after the app closes, so the user has to choose it again. If the whole request is too large for the server, the status is 413, and
the client has a message for one without markup.

### Files that go to a storage service

A large file need not pass through the server. `upload` says where to ask for a better place:

```xml
<file-field name="photo" label="Photo" upload="/uploads"/>
```

1. When the form is submitted, the client sends `POST /uploads` with the file's `name`, `type` and `size`, and
   `Hyper-Request: upload`. This is a request like any other, with the user's cookies and token.
2. The server answers with an address for that one file, such as a signed URL, and what it will call the file:

   ```xml
   <upload url="https://storage.example/photos/8f2?signature=..." ref="photos/8f2">
     <header name="Content-Type" value="image/jpeg"/>
   </upload>
   ```

3. The client sends the bytes there with `PUT` and those headers. **It never sends that service a cookie or
   a token**, nor any other header of the app's own requests. It leaves out a `Cookie` or `Authorization` header even if the
   answer lists one. Without a `Content-Type`, it sends the file's own. It follows no redirect, and any status but 2xx is a
   failure. The address must be `https`, unless the app itself is not.
4. The form is sent as usual, URL-encoded, with `photo=photos/8f2`. If another field has a file without `upload`,
   it is multipart. If the user closed the screen meanwhile, nothing more is sent.

If the upload fails, the client says so and the form stays filled in. A second try sends only the files that
have not arrived. Any other markup in step 2, such as a 422 with the form, is used as if the form itself had been answered.

The server learns that an upload happened only from the form. It must check that the `ref` is one it gave to this
user, and look at the file itself: its size and type are only what the client said. Delete those that no form
came for. In a browser, the service must allow the page's origin (CORS), the `PUT` and the headers.

### Forms that answer while they are filled in

An end time may follow from the start, or a price from the size. There are two ways to ask the server:

```xml
<form post="/bookings">
  <picker name="start" get="/bookings/times" include="form" target="#end">...</picker>
  <picker id="end" name="end">...</picker>
</form>

<form id="order" post="/orders/price" trigger="change" target="#price">...</form>
<button label="Order" submit="order" post="/orders"/>
```

With `include="form"`, an input's own request has every value of the form. It then counts as asking, not as
saving. With `trigger="change"` on the form, a change of any input sends the form's request, after a short
pause while the user is typing. Submitting the form cancels a request that is still waiting or running.

The answer to such a request may replace inputs. The server's values count, except in an input that the user changed
after the request was sent, and in a password field without a `value`. Those keep what the user typed.

### Unsaved changes

`<form guard="Discard changes?">` asks that before the user loses what they entered. It covers every way that
the user can close its screen: swiping a sheet away, going back, a control with `close`, and a link from outside the app that closes it. Another tab closes nothing, so it does not ask. On the web that includes
the browser's back button, and leaving or reloading the page, where the browser asks in its own words. A control with
a `confirm` of its own asks only that.

A control that tells the server first, and is closed by the answer, asks only if it has a `guard` of its own. That says
what the answer may close, with the words of `close`:

```xml
<button label="Cancel" delete="/drafts/7" guard="sheet"/>
```

If a form in there has a `guard` and unsaved changes, its question comes before the request. The form on the control's own
screen always counts, so `screen` also suits an answer that replaces it. If the user stays, nothing is sent. If they
agree, the request is sent, and no answer asks again. If it fails, what they typed is still there, and still guarded. A
submit button never asks, and a client from before this sends the request at once.

Nothing is asked if every input is as the screen was loaded, or as the form was last sent
with success (a status under 400). A `Nav-Close` or any other change by the server never asks. Without
`guard`, a form is closed at once.

### When markup replaces an input

When markup is swapped in, the server's `value` replaces the draft. So does the `value` of an `<update>` that only sets
attributes, also an empty one. Without a `value`, such as one that sets an `error`, it keeps the draft. A background refresh
keeps drafts, so nobody loses typing because another screen changed something. The exception is
an input that saves itself with its own `post`, `put` or `patch`: once that request has ended,
a refresh shows what the server has.

A failed form is an ordinary response: status 422 with a `<screen>` or fragment that shows
the errors. The client applies markup whatever its status code. Every input shows its `error`
under itself, and a screen reader reads it with the input.

### Several lines

A `text-area` is a `text-field` for several lines. It grows with its text from `min-lines` (3) to
`max-lines` (8), and then scrolls. The Return key adds a line and never sends the form. Line breaks are
sent as `\n`. In markup, write one in `value` as `&#10;`, since XML turns any other into a space. The TypeScript
server does so by itself.

### Help with typing

A `text-field` has a `kind`, which brings up the right keyboard and tells the system what it can fill in:
`text`, `email`, `number`, `password`, `code` (a one-time code of digits), `url`, `username` or
[`phone`](#phone-numbers). A client treats a
kind it doesn't know as `text`. A `text-area` has no kind, but takes the rest of these:

| Attribute | Meaning |
| --- | --- |
| `max-length` | The most the user can type, counted as JavaScript's `length` does. The server must check it too. |
| `autofocus="true"` | The field has the focus when it first appears. Use it once on a screen. |
| `autocapitalize` | `none`, `sentences`, `words` or `characters`. `sentences` for `text`, and `none` for every other kind. |
| `autocorrect` | `on` or `off`. `on` for `text`, and `off` for every other kind. |

### Phone numbers

```xml
<text-field name="phone" label="Phone" kind="phone" country="US"/>
```

The number is formatted while it is typed: `(212) 555-0123`. The formatting only adds characters between the digits. It
never drops or moves a digit, also when there are too many. `country` is a code of two letters (ISO 3166) for numbers that are
typed without a prefix. Numbers from everywhere can be typed with a `+`, or with what comes before a number abroad, such as
`00` or `011`.

The server gets the number in E.164: `+`, the country's code and the number, without spaces or the `0` that some countries
write in front of it. All of these are sent as `+442079460958` with `country="GB"`: `020 7946 0958`, `+44 (0)20 7946 0958` and
`0044 20 7946 0958`. A `value` in any of these forms is shown as people in the country write it, and also sent in E.164.

- Nothing checks that a number is complete or exists. The server gets what there is, such as `+1212`, and has to check it.
- Clients know these countries: US, CA, MX, BR, GB, IE, FR, DE, AT, CH, ES, PT, IT, NL, BE, SE, NO, DK, FI, PL, CZ, TR, IL,
  AE, ZA, IN, SG, HK, CN, JP, KR, AU and NZ.
- Numbers of other countries are shown in groups of three: `+998 901 234 567`. With a `+` they are sent in E.164 too.
- Without a `country`, or with one that isn't in the list, a number without a `+` is sent as only its digits.
- There is no place for an extension. Its digits would be part of the number.
- `max-length` does nothing here.
- A client from before this shows a field for `text`, and sends what was typed as it is.

### Suggestions

A `text-field` can hold `option`s, as a `picker` does. While the user types, up to five that fit are listed under it.
Choosing one puts its `value` in the field. The user can always type something else.

```xml
<text-field name="roast" label="Roast">
  <option value="Light" label="Light"/>
  <option value="Dark" label="Dark"/>
</text-field>
```

For a long list, let the server choose. The field asks with what was typed, such as `GET /cities?city=par`, and the
answer takes the place of its options:

```xml
<text-field name="city" label="City" get="/cities" target="this" swap="inner"/>
```

```xml
<response><option value="Paris" label="Paris, France"/><option value="Parma" label="Parma, Italy"/></response>
```

This is an ordinary `change` request, so an answer that comes late never replaces a newer one. All of the first five
are shown, whether or not they contain what was typed. Choosing one does not ask again, and a failed request shows no error.

With `swap="inner"`, an empty `<response/>` to a `get` empties the target. That is how to say that nothing fits.

An `option` can have a request of its own, to fill in more than its field. It can be one from the markup or from an answer:

```xml
<option value="12 Main St" label="12 Main St, Boise" get="/places/7"/>
```

```xml
<response><update target="#city" value="Boise"/><update target="#state" value="ID"/></response>
```

The field shows the `value` at once, and then the request is sent. It has no values, or with `include="form"` all of the
form, with the new one. `open`, `target` and `swap` work as on any control, but a `get` with neither `open` nor `target`
opens nothing here: only its `<update>`s count. The answer changes the inputs that it names, except one that the user
changed after choosing. All others keep what they have. Choosing another suggestion drops the request of the last one.
Choosing also counts as a change of the field, so a form with `trigger="change"` still sends its own request. What an
answer fills in does not. An `option` without a request sends nothing itself, and a client from before this only fills in the field.

### Several choices

```xml
<multi-picker name="extra" label="Extras" value="oat&#10;cinnamon" search="true" custom="true" max="5">
  <option value="oat" label="Oat milk"/>
  <option value="soy" label="Soy milk"/>
</multi-picker>
```

What is chosen is shown as chips, each with a way to remove it. A button that says `placeholder`, or "Choose", opens the
`option`s. `search="true"` adds a search field, `custom="true"` lets the user add a value of their own, and `max` is the
most that can be chosen. The server must check both, since anyone can send anything.

`value` has one value on each line, and in the TypeScript server it can be a list. Each one is sent as a field of its own, in
the order they were chosen: `extra=oat&extra=cinnamon`. When nothing is chosen, nothing is sent, as with checkboxes in HTML.
That goes for one that saves itself too: its request then has an empty body.

A handler that gets only part of a form can't tell from that whether the user removed every choice or the picker was not on
that screen. With `marker="extra-sent"`, every request that has the picker's value also has `extra-sent=true`, whether the
picker is in a form or saves itself:

```ts
const extras = form.has("extra-sent") ? form.getAll("extra") : undefined;   // [] when the user removed them all
```

A client from before this never sends the marker. While there are any, also count a request with an `extra` in it.

### Options with more to them

An `option` of a `picker` or a `multi-picker` has a `value` and a `label`. It can also have a `detail`, which is a few more
words, an `icon` or an `image`, and `disabled="true"`. With `style="chips"` or `style="cards"`, all options show at once:

```xml
<picker name="plan" label="Plan" value="year" style="cards">
  <option value="year" label="Yearly" detail="€96, two months free" icon="heart"/>
  <option value="month" label="Monthly" detail="€9.60 a month"/>
  <option value="team" label="Team" detail="Coming soon" disabled="true"/>
</picker>
```

- They are inputs like any other: the value is sent with the form, `trigger="change"` works, and one with its own `put`
  saves itself.
- In a `picker` one is chosen, and in a `multi-picker` any number up to `max`. For the keyboard and a screen reader they
  are one group of radio buttons or checkboxes.
- A `multi-picker` with these styles has no `search`, no `custom` and no button to open it.
- A disabled option can't be chosen, and can't be taken back if it is. Without a `value`, a `picker` starts with the first
  option that is not disabled. With `value=""`, chips and cards start with none.

The other styles show what they can:

| | `detail` | `icon` | `image` | `disabled` |
| --- | --- | --- | --- | --- |
| `chips`, `cards`, `inline`, the list of a `multi-picker` | yes | yes | yes, in place of the icon | yes |
| `menu` | yes | not on the web | no | yes |
| `segmented` | no | no | no | yes, but SwiftUI draws chips then |

A client from before this draws `chips` and `cards` as a menu, or as a `multi-picker` with a button, without the extras.
There a disabled option can be chosen, so check it on the server.

### Dates and times

```xml
<date-field name="pickup" label="Pick up" kind="datetime" min="2027-01-10T08:00" max="2027-01-31T18:00"/>
```

A `date-field` opens the platform's own picker, in the device's language and with its 12 or 24 hours.

| `kind` | `value`, `min`, `max`, and what is sent |
| --- | --- |
| `date` (default) | `2027-01-10` |
| `time` | `18:00` |
| `datetime` | `2027-01-10T18:00` |

That is always the form, whatever the user sees. **Values are local and have no time zone.** The client doesn't know
which one is meant: the user's, the shop's or the airport's. The server does, so it applies the time zone.

Not every picker can stop at `min` and `max`, so a client changes what lies outside them to the closest of the two. The server
must still check. With no `value` nothing is chosen, an empty value is sent, and the field says `placeholder`, or
"Choose". With `clearable="true"` the user can return to that. In a browser, the browser's own field says what is missing.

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
| `Nav-Open: browser https://…` | The same, [outside the app](#leaving-the-app), such as to connect an account. The same schemes are allowed. |
| `Hyper-Haptic`, `Hyper-Sound` | Let the user [feel or hear](#something-to-feel-or-hear) that something happened. |
| `Hyper-Ask: push` | Last, ask for permission to show [notifications](#notifications). |

They always run in that order: updates, close, tab, open. "Place order" in a sheet can
therefore dismiss the sheet, switch to Orders and push the new order in one response.

A browser may block a new tab that opens some time after the tap that asked for it. The web client then shows a
message with a link.

They work with any status. A 410 can close the screen of something that has gone, and a 409 can open
the newer version. An error with neither markup nor one of these headers, or the next one, shows a
general message.

### A brief message

```
Nav-Message: success Invitation%20sent
```

This shows a short text for a few seconds, over whatever the user sees once the response has been applied.
So it is still there when the same response closes a sheet, opens a screen or replaces the whole app. A
screen reader reads it aloud. It works on success and on an error.

First comes a tone, `accent`, `secondary`, `success`, `warning` or `danger`, and one space. Both can
be left out. The text is UTF-8 and percent-encoded, as `encodeURIComponent` does it, since a
header can't carry every character by itself. The TypeScript server encodes it.

It is for what the user may miss without harm. What they have to act on belongs on a screen, such as an
`error` on the field it is about. Like the other `Nav-` headers, it counts in the answer to a control,
not in one that only loads a screen.

### Something to feel or hear

```
Hyper-Haptic: success
Hyper-Sound: paid
```

An answer to a control can let the phone tap the user's hand, for a payment that went through or a ticket that was
refused. `Hyper-Haptic` is `success`, `warning` or `error`. `Hyper-Sound` names a sound that is built into the app, which the
app registers [as it does an icon](own-components.md#sounds). They come once, when the answer arrives, with any status.

**Neither may be the only sign of something.** Many devices do nothing, the user may have turned them off, and not everyone
feels or hears them. Also show it, such as with a [message](#a-brief-message). A client that doesn't know the header or the name does nothing.

| | Haptic | Sound |
| --- | --- | --- |
| iPhone | The system's three patterns, unless turned off in Settings. iPad has none. | As an alert: not in silent mode, and mixed with any music. |
| Mac | Nothing. | As an alert, at the alert volume. |
| Android | The system's confirm and reject, and a long press for a warning. Before Android 11 all are simpler. Not if touch feedback is off. | As a system sound: not when the phone is silent or vibrates, and mixed with any music. |
| Browser | A short vibration on Android, not in Firefox, and nothing in Safari or on a computer. | Once the user has tapped or typed on the page. On top of music, and in Safari, where it can tell, not in silent mode. |
| Flutter | On Android 11 and later and on iPhone as above, in a browser maybe a plain vibration, and nothing on a desktop. | On Android and iPhone as above. In a browser, except that Safari may stay silent. Nothing on a desktop. |

### Back

Going back is the client's job, and needs no request unless the screen it reveals is out of
date. Android's back button and back gesture do the first of these that applies: pop a
screen, dismiss the sheet, return to the first tab, leave the app. On iOS the same comes
from swiping, the back button and the tab bar. On the web it is
[the browser's back button](#in-a-browser), the Escape key, or a click beside the sheet.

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
  anything but `get`, since the server already has it. A `<hidden>` value always comes from the server.
- Closing the app on purpose, by swiping it away, clears what was saved.
- A saved URL may lead to something that has gone. Answer with a `<screen>` that says so.

HTTP redirects work as in a browser, but only within the app's own origin. A screen's URL is
the last one in the chain. After anything but a `get`, use 303, which always becomes a `get`.

### Opening an address

Every screen has a URL, so an address can open one directly: in a browser, from a link to the server's domain that iOS or
Android gives to the installed app, or from a notification. [Links](https://github.com/mtwichel/hyper_native/blob/main/docs/links.md) says how to set that up.

- The address of a tab selects that tab. Any other screen is pushed in the tab whose `href` is the closest one
  above it, or else in the tab that is showing, which is the first one when the app has just opened.
- The screen can name another tab: `<screen title="Receipt" tab="orders">`. That moves it there when it arrives.
  It counts only for a screen that was opened by its address, and not for one that the user got to by themselves.
- In an app that is already running it goes on top of what the tab shows, a sheet included, so nothing is lost. A
  screen that is already on top is fetched again instead.
- The address of a sheet opens as an ordinary screen, and `close="sheet"` then closes that screen.
- **The server decides who may see it.** An answer other than a 401 is shown, also to someone who is signed out,
  so a public address such as `/sign-up` just works. After a 401 with an `<app>`, the address waits, and opens once an
  `<app>` arrives without an error, which is what signing in answers. It also waits if the app is ended meanwhile.
- An address that has been shown is done. After signing in at `/sign-in` or `/sign-up`, the user therefore gets the first tab, or the
  `start` of the new `<app>`.

## In a browser

The web client follows the same rules, and adds what people expect of a web page.

**Every screen has its own address**, the same one that its markup has. A server that has a web client
answers a request that accepts `text/html` with the page, whatever the address, and the page then asks for
the `<app>` and the screen. Both answers need `Vary: Accept`. The rest is as for [any address](#opening-an-address).

**Anything that opens a screen is a link**, so it can be opened in a new tab or copied. This is one more
reason why a `get` must never change anything.

**The browser's back button closes** what was opened last: a screen, a sheet, or a change of tab. The
forward button opens it again. The app's own back button and the browser's do the same. A screen that the server closed with
`Nav-Close`, such as a form that was sent, is skipped both ways. So is everything from before the user signed in or out.

**Reloading the page is the refresh.** The user returns to the same place, with what they had
typed, as in [Reopening](#reopening). That lasts until they close the browser's tab.

**Cookies** belong to the browser, and other sites can make it send them. Give a session cookie
`SameSite=Lax` or `Strict`, so that no other site can send a form in the user's name. The TypeScript server's
cookies are `Lax` unless you say otherwise.

The client must come from the same origin as the server. It keeps no [copies](#the-on-device-cache) of screens,
and so needs a connection to open.

## Signing in

The server decides who is signed in, and what someone who is not gets to see. A request can
say who sent it in two ways, and an app may use both.

**Cookies** work as in a browser. The client keeps what `Set-Cookie` gives it, sends it back
with every request to that server, and follows `Domain`, `Path`, `Expires`, `Max-Age` and
`Secure`. A cookie with `Max-Age` or `Expires` outlives the app's process. One without lasts
until the process ends, which on a phone can be any moment, so give a session cookie a
`Max-Age`. A `Secure` cookie needs `https`, on a development server too.

**Bearer tokens** come from the app, for services such as Firebase and Supabase whose own
libraries sign the user in. The app gives the client a function that returns the current token,
and every request carries `Authorization: Bearer <token>`. After a 401 the client asks that
function for a new token, and sends the request once more if it gets a different one.

Neither ever goes to another origin, not even through a redirect.

### Changing who is signed in

Answer any request with an `<app>`, and it replaces everything on screen: tabs, stacks, sheets,
and all that the last user saw. So signing in is a form whose answer is the app, and signing out is
a button whose answer is the way back in.

```
POST /sign-in   ->  200, Set-Cookie: session=…; Max-Age=2592000, <app> with the tabs
POST /sign-out  ->  200, Set-Cookie: session=; Max-Age=0,        <app href="/sign-in"/>
```

A session can also end by itself. Answer **401 with an `<app>`** that leads to signing in,
whatever was asked for: the shell, a screen or a change. The client then also forgets the
stacks it had saved. If several requests get that answer at once, only the first one counts.

To sign in on a service's own page, use [`open="auth"`](#signing-in-on-a-page).

To sign in with a service's own library, register a component for it. It runs the library's
sign-in, and then its control, such as `post="/session"`. That request carries the new token, and the
answer is the `<app>`.

## Staleness

A screen two levels down the stack is out of date once the user edits something above it.
The standard [HTTP cache groups](https://www.rfc-editor.org/rfc/rfc9875.html) headers
describe exactly this:

```
GET /orders      ->  Cache-Groups: "orders"
POST /orders     ->  Cache-Group-Invalidation: "orders"
```

Live screens in an invalidated group are fetched again: at once if visible, otherwise when
the user returns to them. As in the RFC, invalidation counts only on unsafe methods. It also
counts for a screen that was still loading at the time, since its answer may be from before.

Time makes screens out of date too. When the app comes back after a minute or more in the
background, every live screen counts as changed: the visible one is fetched at once, and the
others when the user returns to them. What the user has typed stays. The tabs are not fetched
again. For anything that must be fresher, use `trigger="every 30s"`.

Use `<update>` when the server knows the new markup and wants it on screen now. Use groups
when it only knows that something changed.

## The on-device cache

The cache makes a screen appear at once, and lets the user read it with no connection. It follows
HTTP ([RFC 9111](https://www.rfc-editor.org/rfc/rfc9111.html) and
[RFC 5861](https://www.rfc-editor.org/rfc/rfc5861.html)), so the server says what may be kept and
for how long, with headers it already knows.

### What is kept

The client stores the answer to a `get` that loaded the shell or a screen, if all of this holds:

- Its status is 200 and its root is an `<app>` or a `<screen>`.
- `Cache-Control` gives it at least one of the three times below.
- `Cache-Control` has no `no-store` or `no-cache`, and there is no `Vary: *`.

With no such header nothing is stored: the client never guesses. Fragments are not stored, and
neither is any answer to a change.

A copy belongs to its URL, which after a redirect is the last one. The shell and screens are
stored apart, so one URL can have both. The whole cache is emptied when `Hyper-Catalogs`, the app's
version or build, the time zone or the languages change, also while the app runs, since the server may
now answer differently.

### When a copy is shown

`Cache-Control` gives up to three times, in seconds. `max-age` counts from when the answer was made, and
the other two from when `max-age` has passed.

| Within | The client |
| --- | --- |
| `max-age` | Shows the copy, and sends nothing. |
| `stale-while-revalidate` | Shows the copy at once, and fetches a new one behind it. |
| `stale-if-error` | Fetches first. Shows the copy only if that fails. |
| none of them | Fetches, and shows no copy. |

"Fails" means that the server can't be reached, or answers 500, 502, 503 or 504. No answer within 5
seconds counts too, but the request goes on, and its answer is still shown when it comes. `must-revalidate`
turns off the last two times.

These suit most screens:

| The screen | `Cache-Control` |
| --- | --- |
| Most: a list, a profile, the shell | `max-age=0, stale-while-revalidate=86400, stale-if-error=604800` |
| Rarely changes: help, a menu | `max-age=3600, stale-while-revalidate=86400, stale-if-error=604800` |
| Must not flash an old value, but is useful offline: a balance | `max-age=0, stale-if-error=604800` |
| Must never be on the device: a recovery code | `no-store` |

Copies are only for a screen that has nothing to show yet: one that was just opened, or that comes
back after the app was closed. Pulling to refresh, a changed group, `trigger="every 5s"` and coming
back after a minute always ask the server, whatever `max-age` says.

### When the new one arrives

It replaces the copy in place, as any background refresh does: what the user has typed stays.

With an `ETag`, the client sends `If-None-Match`, and the server can answer **304** with no body. The copy
then counts as just arrived, with the times and groups of the 304, if it has any. A hash of the markup makes a good
`ETag`. It saves the download, not the round trip.

If the answer is any other error, such as a 404, the copy is deleted, and the error is shown in place of it.

**The shell** needs more care, since the user may have moved on already. A tab with the same id and
`href` keeps its stack, and gets its new title, icon and badge. Other tabs are added or removed. If the
selected one is removed, the first is selected. An `<app>` with a 401 replaces everything, as always.

### When something changes

After a successful change (any method but `get`), these copies are deleted:

- those in a group that `Cache-Group-Invalidation` names, and
- the one at the URL that the change was sent to, as HTTP requires.

An answer to a `get` that was sent before the change is shown by the rules above, but not stored if
it is one of these.

**An `<update>` changes live screens, and never a copy.** If a screen may be stored, then a change to
what it shows must name its group, even if an `<update>` has already corrected the screen the user sees.
Otherwise the old value is back the next time the screen opens.

The shell is the exception: leave it out of every group. Only a launch fetches it, so once its copy is
deleted, the app can't open without a connection until the next launch with one. An old badge
on a tab is corrected as soon as that launch gets its answer.

### Whose copies they are

One user must never see another's screens. The client can't tell who is signed in, so it uses what it
can see. It empties the whole cache:

- whenever an `<app>` replaces the shell, which signing in, signing out and a 401 all do, and
- when the app's token function returns nothing, but the copies were made with a token.

An answer to a request that was sent before the cache was emptied is not stored.

A copy can outlive a session that ended elsewhere. Someone who is blocked, or signed out from
another device, can still read stored screens until the app next reaches the server, or until the
copies' time is up. Choose the times with that in mind, and use `no-store` for what can't wait.

### Without a connection

A screen that shows old content because a fetch failed says so, with a small native notice: "Can't reach the
server. Showing what was here at 10:42." That includes a live screen that could not be refreshed. The
notice goes away with the next answer. The client tries again when the user pulls to refresh, or returns
to the screen or the app.

Changes need a connection. They fail with a message, as they do now, and are never queued to be sent
later: the server decides what a change means, and by then it may mean something else.

Images are not part of this. On Android and in Flutter they are only kept while the app runs, so there a
screen shown offline after a restart has placeholders.

### Where it is

In the app's own cache folder, which other apps can't read, backups leave out, and the system may
empty. The client keeps at most 20 MB and drops what was used longest ago. A copy is deleted once
all its times have passed. If the device's clock was moved back to before a copy was made, that copy is not used.

Reopening works as described above, and saves no content of its own. Screens it brings back load like any
others, so a copy can fill them. Swiping the app away forgets the stacks, but not the copies.

In a browser, neither the web client nor the Flutter one keeps copies. Both always ask the server.

### Not in the first version

- Fragments, so a list's later pages need a connection.
- The shell that answers a sign-in form, since it is the answer to a `post`. The app opens without a
  connection only after it has once been opened with one while signed in.
- Copies shipped inside the app, for a first launch with no connection.
- Fetching screens before the user opens them.

## Components

Built-in components and registered ones are the same thing: a tag, and a native view
registered for it. The `core` catalog has these.

- **Layout**: `column` `row` `card` `carousel` `list` `grid` `section` `slot` `spacer` `divider`
- **Content**: `text` `icon` `image` `code-image` `video` `avatar` `avatar-stack` `item` `badge` `chip` `banner` `progress` `countdown` `empty`
- **Actions**: `button` `menu` `swipe-actions`
- **Input**: `form` `hidden` `text-field` `text-area` `date-field` `file-field` `toggle` `picker` `multi-picker` `stepper`

A `column` aligns what is in it, and also the lines of each `text` in it, to its `align`: `leading`
(the default), `center` or `trailing`. The nearest `column`, `section`, `card` or `banner` counts, and all but the first are always leading.
A `column` or an `item` in a `column` or `card` is as wide as that is. A `chip`, a `text`, or a `button` that is not `primary` keeps its own width.

The `style` of a `text` is `title`, `headline`, `body` (the default), `subheadline`, `caption` or `quote`. A `quote` is a
paragraph with a bar in front, in the color of its `tone`, or a quiet one. A client that doesn't know a style draws `body`.
`max-lines` is how many lines it may have, and what doesn't fit ends in "…". An older client shows all of them.

The `style` of a `button` is `primary` (filled), `secondary`, `outlined` or `plain` (the default). A client that doesn't know
one draws `plain`. How large the text is, and what shape the buttons have, is up to the theme that is built into the app.

A `text` can have `b`, `i`, `s` (struck through), `code` and `link` in it, also inside each other. A `link` is a control like any other, except
that only a tap triggers it. Space is dropped at both ends of the `text`, and kept between its parts. Any other tag in
there shows only its words. To change a part, replace the whole `text`.

```xml
<text>By continuing you <b>accept</b> the <link get="/terms" open="sheet">Terms</link>.</text>
<text>Use <code>npm test</code>, <s>not <code>make</code></s>.</text>
<text style="quote">Simple is better than complex.</text>
```

An `image` is as wide as it can be, and `ratio` is its width divided by its height, 1 by default.

| Attribute | |
| --- | --- |
| `shape` | `rounded` corners, or a `circle`, which ignores `ratio`. Square corners by default. |
| `fit` | `cover` fills the frame and cuts off the rest. `contain` shows all of the picture. |
| `zoom` | With `true`, a tap opens it full screen, where the user can pinch. A control on the image comes first. |

A plain box shows while it loads, and a box with a broken picture if it can't be loaded.

A `video` plays with the platform's own player, or one that looks like the platform. Its `ratio` is 16 to 9 by default (`1.78`), so give it that of
the video: then nothing moves when it loads.

```xml
<video src="/films/lisbon.mp4" poster="/films/lisbon.jpg" label="Three days in Lisbon" ratio="1.78"/>
<video src="/clips/waves.mp4" label="Waves" autoplay="true" loop="true" controls="none"/>
```

| Attribute | |
| --- | --- |
| `poster` | A picture to show until it plays. With one, nothing of the video is loaded before that. |
| `label` | What it shows, read aloud. |
| `shape` | `rounded` corners. Square ones by default. |
| `fit` | `contain` shows all of the video, and is the default. `cover` fills the frame and cuts off the rest. |
| `autoplay` | With `true`, it starts by itself, **always without sound**, since browsers allow nothing else. The user can turn the sound on. |
| `loop` | With `true`, it starts again at the end. |
| `controls` | With `none`, there is nothing to play, pause or seek with. Use it only with `autoplay`. |

It plays only while the user can see it: at least a fifth of it is in view, on the screen in front, in an app that isn't in the
background. Otherwise it pauses. One with `autoplay` that was playing goes on when it is back, and any other waits for the user. If the device asks for less motion,
nothing starts by itself. When markup changes but `src` does not, it plays on.

A video with a request of its own, such as `get`, has no controls: a tap anywhere sends the request.

Two things are up to the server of the file. **It must answer range requests** (status 206), or Apple's devices and Safari
don't play it. Storage services and CDNs do that. And the format has to suit every client: an MP4 with H.264 and AAC does.
HLS (`.m3u8`) works on Apple's devices and Android, but not in every browser. Subtitles have to be in the video or in the HLS playlist.
Like an image, it is asked for without a cookie or token, so a private one needs [a signed address](#private-images).

An `image` can also show a picture that is built into the app, at once and with no connection. `asset` is the name that the app
registered it with, and comes before `src`. If the app has no such picture, `src` counts, and a debug build reports the name.
When there is nothing to show, because it can't be loaded or there is no address, `fallback-asset` names a built-in picture for its
place, or else `fallback-icon` an icon. Neither changes the size or the shape. A client that doesn't know these uses `src`,
so give both while old versions of the app are in use.

```xml
<image asset="logo" src="/logo.png" label="Northside Coffee" fit="contain"/>
<image src="/menu/latte.jpg" label="Latte" ratio="1.5" fallback-asset="cup-outline"/>
```

A `badge` inside an `image` is on top of it, in its `corner`: `top-leading`, `top-trailing`, `bottom-leading`, or
`bottom-trailing`, the default. A `progress` with a `value` is a bar along the lower edge, which a `circle` doesn't have. A client
gives both a solid color behind them, so that they can be read on any picture. They are part of it: a screen reader reads them after
the `label`, such as "Lisbon, 12:34, 40%", and a control goes on the `image` and not on what is inside. A client that
doesn't know this shows only the picture.

```xml
<image src="/lisbon.jpg" label="Three days in Lisbon" ratio="1.78" get="/videos/7">
  <badge>12:34</badge>
  <progress value="0.4"/>
</image>
```

A `code-image` draws its `value` as a code for a scanner, with no request. `kind` is `qr` (the default), for up to 2331 bytes of
UTF-8 text, or `code-128`, a barcode for up to 80 letters, digits and signs of ASCII. It is dark on light in dark mode too, with the
empty space around it that a scanner needs. A screen reader reads `label`. For a value that doesn't fit, or an unknown `kind`, a
debug build shows a message and a release build nothing. An older client has no such component, so put an `image` of the code in a
`fallback`.

```xml
<code-image value="https://example.com/gift/7" label="Code for the gift card"/>
<code-image kind="code-128" value="GIFT-1234" label="Gift card GIFT-1234"/>
```

An `avatar` shows the picture at `src`, or the initials of `name` while there is none. It can have an `asset` too, and a
`fallback-asset` or `fallback-icon`, which then takes the place of the initials. An `avatar-stack` holds
avatars, and shows the first `max` of them, 5 by default, and then how many more there are. Its own `size`
counts for all of them. A screen reader reads the stack as one thing, with every name in it, so a control goes on the
stack and not on an avatar inside.

```xml
<avatar-stack max="3" size="small" get="/trips/7/people">
  <avatar name="Ada Lovelace" src="/people/1.jpg"/>
  <avatar name="Alan Turing"/>
</avatar-stack>
```

A `row` with `wrap="true"` goes on below when it is full. A `spacer` in it does nothing.

A `carousel` puts any elements in a row that scrolls sideways, such as cards or components of the app's own. The native clients draw only
those in view, so it can be long. It can be anywhere, also in a `list` or between two.

```xml
<carousel label="New drinks" item-width="200">
  <card get="/menu/latte"><text style="headline">Latte</text></card>
  <card get="/menu/mocha"><text style="headline">Mocha</text></card>
</carousel>
```

With `item-width`, every one of them is that wide. Without it, each is as wide as it needs to be, up to 280. `label` says what they
are, and is only read aloud. In a `<screen>` with no margins of its own, `padding` keeps the first and the last from the edges, and the others
scroll up to them. A swap with `append` adds to it. A client from before this shows only its `<fallback>`.

A `card` puts what is in it on a surface of its own. A `banner` is a notice with a `tone`, `title`, `message` and
`icon`, and a `button` inside is its action. A `chip` is a small label with text inside, and an `icon` and a `tone` if it needs
them. Each can be a control, and then all of it reacts to a tap.

```xml
<banner tone="warning" icon="info" title="Your card has expired" message="Add a new one to keep your trips.">
  <button label="Add a card" get="/cards/new" open="sheet"/>
</banner>
<row wrap="true"><chip icon="check" tone="success">Paid</chip><chip get="/trips?with=ada">Ada</chip></row>
```

A `chip`, a `card` or an `item` with `selected="true"` looks chosen: it gets the accent color, and a check for those who
can't tell the colors apart. A screen reader says that it is selected. Use `selected="false"` on the others, so that it
says that they are not. An `<update>` can change it, or
[the tap itself](#selected-at-the-tap). A client from before this shows the element as it was.

```xml
<row wrap="true">
  <chip id="s" selected="true" put="/size?value=s">Small</chip>
  <chip id="m" selected="false" put="/size?value=m">Medium</chip>
</row>
```

An `empty` says that there is nothing to show, in the middle of the space there is. What is inside it before the first
`button` takes the icon's place, such as an `image` or a component of the app's own. The first `button` and
all that follows it go below the words. With no icon and no picture, there is only text.

```xml
<empty title="No friends yet" message="Plan a trip together.">
  <image src="/art/friends.png" fit="contain"/>
  <button label="Add friends" style="primary" get="/friends/new" open="sheet"/>
</empty>
```

An `item` draws its `title`, `subtitle`, `detail` and `icon`, and what is in its two slots: `<leading>`, in
front, and `<trailing>`, at the end. Any element can be in them, also a registered one, and
[a control there](#controls-inside-controls) gets its own taps.

```xml
<item title="Zoe" subtitle="Wants to follow you" get="/people/zoe">
  <leading><image src="/zoe.jpg"/></leading>
  <trailing><button label="Accept" post="/requests/zoe"/></trailing>
</item>
```

In a `list`, an `item` has the padding of a row. Anywhere else it has none at its sides: the `card`, `column` or
screen it is in gives it that, so it lines up with what is above and below.

With `tone="secondary"`, an `item` is quieter: a message that was read, or a person who can't be chosen. Its words and
`icon` get that color, which can still be read, and what is in its slots keeps its own. It can be tapped as before.
It has no other `tone`.

A slot takes only the room it needs. An `image` in one is 40 wide, and the label of a `toggle`, `picker` or
`stepper` is only read aloud, since the row says what it is for. Titles line up with those of rows with an
`icon` as long as `<leading>` is no wider than one. Other children of an `item` are ignored, with a warning
in the log of a debug build. A client from before the slots ignores these too.

`swipe-actions` can hold several buttons. The SwiftUI client shows them all, and so does the web
client, which has them at the end of the row when there is a mouse. In the other two, a full swipe runs the first one for that edge, and the rest are only in the screen
reader's menu. If an action
matters, offer it somewhere else too.

Icons are names such as `bag`, which each client maps to its platform's own.

A registered component gets attributes, children and one function that runs its control. It
must not make requests itself, and only presents: what is on the menu stays on the server.

### Maps

A `<map>` holds `<pin>`s, each with a place, a title and a control, which a tap runs:

```xml
<map id="shops" label="Shops near you">
  <slot id="pins">
    <pin id="soho" latitude="51.513" longitude="-0.136" title="Soho" selected="true" get="/shops/soho" open="sheet"/>
  </slot>
  <fallback><text>Update the app to see the map.</text></fallback>
</map>
```

It shows all of its pins at first. An `<update>` can then add, move, remove and select pins, and the map stays where the user
left it. A pin without a valid `latitude` and `longitude` is left out.

Clients have it in [a package of its own](https://mtwichel.github.io/hyper_native/map/), so an app may lack it.

### Selected at the tap

With `select="true"`, a control that has a request shows its choice at the tap, before the server has answered. With a
`group` too, one of all those on the screen with the same `group` is selected, so the last one no longer is. Without a
`group`, each tap turns it on or off.

```xml
<row wrap="true">
  <chip id="s" group="size" select="true" selected="true" put="/size?value=s">Small</chip>
  <chip id="m" group="size" select="true" selected="false" put="/size?value=m">Medium</chip>
</row>
<chip id="fav" select="true" selected="false" put="/favorites/7">Favorite</chip>
```

- It is a guess, and the server's answer always wins. What the answer says about `selected` is what is shown, also if it is
  something else. With a 204, or an answer that says nothing about it, the choice stays.
- After an error, what was selected before is back, and the user is told as after any other request.
- With several quick taps, the last one counts. The server gets the changes one after the other, in the order of the taps.
  A `GET`, such as one that filters a list, does not wait, and an answer that comes after that of a later tap is ignored.
- Meanwhile the control does not look busy, and it can be tapped again.
- The client knows an element by its `id`, or by the address of its request if it has none. So give it an `id` if the
  answer may change that address, or if another one in the group has the same.
- It does nothing for a `GET` that opens a screen, or for a button that only sends a form with `submit`. For a choice in a
  form, use a [`picker`](#options-with-more-to-them).
- A client from before this changes nothing until the server answers. So answer with the new `selected` of each element if
  such clients are in use, or with the new screen.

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
| `Hyper-Request` | `app`, `screen`, `fragment`, `theme` or `upload` |
| `Hyper-Platform` | `ios`, `macos`, `android` or `web`: the system, whichever client runs on it |
| `Hyper-Client` | `ios; version="2.1.0"; build="45"; push; reminders`: the system again, the app's own version, and whether it can have notifications and [reminders](#reminders) |
| `Hyper-Time-Zone` | `Europe/Paris` |
| `Accept-Language` | `fr-CA, en;q=0.9`: the user's languages, best first |
| `Hyper-Push-Token` | What the app registered for notifications, in every request but a `get` |
| `Hyper-Catalogs` | `core/1, coffee/1` |
| `If-None-Match` | The `ETag` of the client's copy, if it has one |
| `Cookie` | What the server set earlier |
| `Authorization` | `Bearer …`, if the app has a token |

One response should work everywhere. A server that wants to tailor one reads these, and
must then list what it read in `Vary`.

A client leaves out what it doesn't know, and an app from before a header existed never sends it. So
treat a missing or odd value as unknown, never as an error. The TypeScript server gives handlers and
`auth.user` a typed `device`, where such a value is undefined:

```tsx
app.get("/visits", ({ device }) => {
  const format = new Intl.DateTimeFormat(device.languages, { timeStyle: "short", timeZone: device.timeZone });
  return <VisitsScreen times={visits.map((visit) => format.format(visit.at))} />;
});
```

A web page has no version of its own, unless the app passes one to `mount`.

### Making people update

Answer an app that is too old with another shell. It has nowhere else to go, and the link
opens the store:

```tsx
const oldest: Record<string, number> = { ios: 40, macos: 40, android: 38 };
/** False for an app that doesn't say, so that a mistake here locks nobody out. */
const isTooOld = ({ platform = "", build }: Device) => Number(build) < oldest[platform];

app.public.get("/", ({ device, user }) =>
  isTooOld(device) ? <app href="/update" /> : user ? <Shell user={user} /> : reply(<app href="/sign-in" />, { status: 401 }));
app.public.get("/update", ({ device }) => (
  <screen title="Time to update">
    <empty title="This version no longer works" message="The new one is in the store." icon="info" />
    <button label="Update" style="primary" open="browser"
      get={device.platform === "android" ? "https://play.google.com/store/apps/details?id=com.example.shop" : "https://apps.apple.com/app/id123"} />
  </screen>
));
```

This reaches an app when it opens. To stop one that is already open, give the same `<app>` as the answer to
anything else it asks for. Give this shell no `cache`, so that the updated app starts afresh.

## Notifications

The server sends notifications itself, through a push service such as Apple's or Firebase's. The protocol has
only what surrounds that: when to ask, where the token goes, and what a tap opens. A
[guide](https://github.com/mtwichel/hyper_native/blob/main/docs/push.md) shows one complete setup.

The shell says where tokens go: `<app push="/devices">`. The app that embeds the client has a function that returns
the device's token, and that may ask the user only when the client says so. Without either, nothing here happens.

- **The server decides when to ask**, with a control, `<button label="Notify me" ask="push"/>`, or with the
  header `Hyper-Ask: push` on the answer to a control. `confirm` works too, to explain it first. The system asks only once, ever, so ask when the reason is
  clear, never at the start.
- After asking, the client posts `token=…&permission=granted` to that path as a form, or `permission=denied`. The answer is
  used like that of any control, so it can change the button. It can't ask again.
- Without asking, the client posts the same whenever a shell arrives, the app returns, or the push service has a new token, but only if
  this shell's server doesn't have that token yet. When the user has turned notifications off, it posts the old `token` with
  `permission=denied`. The answer to these is ignored, and a request that failed is sent again the next time.
- **Signing out**: every request but a `get` carries the registered token as `Hyper-Push-Token`, so the handler
  knows which device to forget. When a shell without `push` arrives, the client forgets it as well, and after the next one with `push`
  it registers again, for whoever is signed in then.
- **A tap** opens the path in the notification as [an address](#opening-an-address), so it is safe with any path, works
  when the app was closed, and waits until the user has signed in.

A token only says where to send. Never take it as proof of who someone is. An app that can't have notifications has no
`push` in `Hyper-Client`: don't show it the button.

## Where the user is

A control can send where the user is along with its request, such as for the shops nearby. A
[guide](https://github.com/mtwichel/hyper_native/blob/main/docs/location.md) says what each app needs for it.

```xml
<button label="Shops near me" get="/shops/near" ask="location" target="#shops"/>
```

```
Hyper-Location: granted; latitude=52.37; longitude=4.90; accuracy=812
```

- **Only when the user runs it.** The first time, the system then asks the user whether the app may know. A control that runs by itself, with
  `appear`, `every`, `after` or as a `<countdown>`, does nothing with this `ask`, so nothing can ask when the app opens. `confirm` works too, to explain it first.
- `ask="location"` is about right: the client rounds to two decimals, which is about a kilometer. That is enough for a city, the
  weather or most shops. `ask="precise-location"` is as exact as the device and the user allow.
- `latitude` and `longitude` are in degrees, and `accuracy` is how far from there the user may be, in meters.
- `Hyper-Location: denied` says that the user refused, now or earlier, and `unavailable` that the device can't tell, that location is turned off, or
  that the app was built without it. The request is sent all the same, so answer with another way, such as a field for the city.
- **It is only for the app's own server.** It goes in a header, never in the address, and to no other server, not even with an `<upload>`.
  No client logs or keeps it. So it can't go with a `get` that opens a screen, which has to have an address that works again: give the
  `get` a `target`, or use a `post`. The TypeScript server gives it to the route as `location`, and logs only addresses.
- A client from before this sends the request without the header, so `location` is undefined.

## Reminders

A control can have the device tell the user something later, by itself: a match that starts, or a parking ticket that runs out. A
[guide](https://github.com/mtwichel/hyper_native/blob/main/docs/reminders.md) says what each app needs for it.

```xml
<button label="Remind me" post="/matches/7/reminder" remind="match-7" remind-at="2027-05-03T18:40:00Z"
  remind-title="Kick-off" remind-message="Reds against Blues" remind-open="/matches/7"/>
<button label="Don't remind me" post="/matches/7/no-reminder" forget="match-7"/>
```

- `remind` is the reminder's id. Another one with the same id takes its place, and a control with `forget` removes it, also if it is
  already on the screen of the device.
- `remind-at` is an instant, with `Z` or an offset. A reminder needs this and `remind-title`. `remind-message` and `remind-open` can be left out.
- A tap opens `remind-open` in the app, exactly as a [notification](#notifications) opens its `path`.
- **Only when the user runs it**, as with [`ask="location"`](#where-the-user-is): not with `appear`, `every`, `after` or a `<countdown>`, and not
  with a `get` that opens a screen. The first time, the system asks the user whether the app may show notifications.
- The request then has `Hyper-Reminder: granted`, `denied` if the user refused, now or earlier, or `unavailable` if the app can't, or
  the time has passed or can't be read. The device sets or removes the reminder once the server has answered with a success. So an answer of 400 or more leaves all as it was.
- **Signing out removes them all**, and so does any other answer with a new `<app>`, since someone else may be signed in after it. Neither do reminders survive a 401 when the app starts.
- An app that can do this says so with `reminders` in `Hyper-Client`, which the TypeScript server gives as `device.canRemind`. A
  browser can't, and neither can an app from before this, which sends the request without `Hyper-Reminder`. Leave the control out for those.

## Security

- Requests go only to the app's own origin. Any other URL opens only with
  `open="browser"`, and only with a scheme that [the app allows](#leaving-the-app). Images may come from
  anywhere, and files may go where an `<upload>` says.
- Any app or page can make a link, so a link from outside opens only if its scheme, host and port are the
  server's own, and it has no user name in it. What it opens is a `get`, which must never change anything.
- Cookies are kept in the app's private storage, not in the system's keychain. A token is never
  stored: the app's function gives it for each request.
- Images are loaded apart from all this, and the client adds no cookie or token to them. See below.
- A client may keep an image for as long as the app runs. When a picture changes, change its URL.
- Only registered tags are ever created, and attributes are data, never code.
- Servers must escape user content. The TypeScript server always does.

### Private images

An image or a video may come from anywhere, so the client never proves who the user is when it loads one. That way no
redirect or mistake can send a cookie or token to another origin. Only a browser adds the cookies it already has for an
address by its own rules, and an app can't count on that.

Give a private image an address that proves it by itself: signed by the server, for that one picture, and
valid for a short time. File storage such as S3 can make these, and so can a few lines of your own:

```ts
const sign = (path: string, until: number) =>
  createHmac("sha256", secret).update(`${path} ${until}`).digest("base64url");

// While drawing a screen, after checking that this user may see the photo.
const hour = 3600_000;
const until = (Math.floor(Date.now() / hour) + 2) * hour;
const src = `${path}?until=${until}&signature=${sign(path, until)}`;
```

The server's image address then checks the signature with `timingSafeEqual`, and the time. Round the time as here, so
that the address stays the same for a while: a new one makes the client load the picture again. Whoever has the address
can see the picture until then, so keep it out of logs, and answer with `Cache-Control: private`.

## Known limits

- High-frequency input, such as drawing or dragging, belongs inside a registered component.
- Every action costs a round trip.
- After reopening, lists start at their top. Only the Compose client also tries to keep the
  scroll position.
- Not designed yet: animation hints, updates that the server sends to an open screen
  and changes made offline.
