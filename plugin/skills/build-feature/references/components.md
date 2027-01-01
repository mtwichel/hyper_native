# Built-in tags

The types are in `node_modules/hyper-native/jsx-runtime.d.ts`, so `npm run check` catches a wrong
name or value. A false or undefined attribute is not sent. Every tag marked * can also carry a
control: `id`, `get`/`post`/`put`/`patch`/`delete`, `open`, `target`, `swap`, `trigger`,
`confirm` (with `confirm-title`, `confirm-label`), `loading-title`, `close`, `guard`, `share`, `share-url`, `share-subject`, `copy`, `ask`, `remind`, `forget`, `include`, `disabled`.

`ask` is `push`, or `location` or `precise-location` to send where the user is along with the request.
`remind` with `remind-at` and `remind-title` has the device remind the user later, and `forget` removes that.

`trigger` is `tap`, `change`, `appear`, `every 5s` or `after 20s`, which runs once, that long after the element arrived.

`open="browser"` takes `http`, `https`, and the schemes that every client lists in `schemes`, such as `mailto`,
`sms`, `webcal` or `geo`. Adding one needs a new build.

`open="auth"` with `callback="/path"` opens a sign-in page and asks for the path afterwards. The skill `add-auth` has more.

## Structure

| Tag | Attributes |
| --- | --- |
| `app` | Holds `tab`s. For an app without tabs, `href` is its first screen. `start` is a screen to begin with, such as a welcome. `push` is where the app posts its token for notifications. `theme` is where it gets its `theme`. |
| `theme` | Holds `color`s that replace the app's own. What is left out stays. See the protocol. |
| `color` | `name` (`accent`, `background`, `row`, `secondary`, `success`, `warning`, `danger`, `bar`, `on-bar`), `value`, `dark`. Both are `#rrggbb`. |
| `tab` | `id`, `title`, `icon`, `href`, `badge`. Use two to five. |
| `accessory` | `id`. In an `app`, a place beside the tabs for one thing that stays through pushes and other tabs, such as a player. Fill and empty it with `<update swap="inner">`, as a `slot`. Not in sheets. A new `<app>` replaces it, so signing in or out clears it. |
| `screen` | `title`, `title-display` (`large`, `inline`), `bar` (`hidden`, or `overlay` on the picture the screen begins with), `tab` (the id of its tab, for when it is opened by its address) |
| `toolbar` | Holds `button`s and `menu`s with a `placement` |
| `search` * | `name`, `placeholder` |
| `response`, `update`, `fallback` | See the protocol |

## Layout

| Tag | Attributes |
| --- | --- |
| `column` * | `spacing`, `align` (`leading`, `center`, `trailing`; also for the lines of `text` in it), `padding` |
| `row` * | `spacing`, `align` (`top`, `center`, `bottom`), `wrap` (goes on below when it is full; a `spacer` then does nothing). Not for a `text-field`, which takes the full width. |
| `card` * | `spacing`, `padding` (16 by default), `selected`. Holds anything. As wide as it can be, so put it in a `column` with `padding`. |
| `carousel` * | Any elements in a row that scrolls sideways. `item-width` (without it, each is as wide as it needs to be, up to 280), `spacing`, `padding` (at its two ends, for one that goes up to the edges of the screen), `label` (read aloud). It can be long, and can be anywhere. |
| `list` * | `style` (`plain`: from edge to edge, without cards, if every list of the screen has it). Each child is a row, or a `section`. Put it directly in the `screen`, or in a `form` or `slot` there, not in a `column`. What is before and after it scrolls along, such as a header, and needs no padding. |
| `grid` * | Cards in as many columns as fit, such as products. `min-item-width` (160), `spacing` (12). Put it where a `list` can be, not in a `column`. For the next page, make the last card `<card trigger="appear" get="/products?page=2" target="this"><progress/></card>`. |
| `section` * | `header`, `footer`. With `collapsible="true"`, a tap on the header opens and closes it, with no request. It starts closed, unless it has `expanded="true"`. Its inputs are sent either way, and it opens for an input with an `error`. Give it an `id` if another has the same header. |
| `slot` | `id`. Can have a request with `trigger="after 20s"`, to fill itself later. Draws only what is in it, so nothing while empty. Fill and empty it with `swap="inner"`, since the default swap replaces the slot itself. |
| `spacer`, `divider` | |

## Content

| Tag | Attributes |
| --- | --- |
| `text` * | `style` (`title`, `headline`, `body`, `subheadline`, `caption`, `quote`), `weight` (`regular`, `semibold`, `bold`), `tone`, `max-lines`. Sizes are in the theme of each client. |
| `b`, `i`, `s`, `code`, `link` * | Only inside `text`, around some of its words: `<text>Read the <link get="/terms">Terms</link>.</text>`. In JSX, a line break before or after a tag drops the space there, so write `{" "}`. |
| `icon` * | `name`, `size` (`small`, `medium`, `large`), `tone` |
| `image` * | `src`, `asset` (a picture that the app has registered, which comes before `src`), `fallback-asset` and `fallback-icon` (what shows when it can't be loaded), `label` (read aloud), `ratio` (width divided by height), `shape` (`rounded`, `circle`), `fit` (`cover`, `contain`), `zoom` (opens full screen). It carries no cookie or token, so a private one needs a [signed address](protocol.md#private-images). A `badge` inside is on top of it, in its `corner` (`top-leading`, `top-trailing`, `bottom-leading`, `bottom-trailing`), and a `progress` with a `value` along its lower edge, such as how much of a video was watched. |
| `code-image` * | `value`, `kind` (`qr` or `code-128`), `label` (read aloud). A code for a scanner, which the app draws itself. A QR code holds any text, and a barcode up to 80 characters of ASCII. |
| `video` * | `src`, `poster` (shown until it plays, and nothing of the video loads before then), `label` (read aloud), `ratio` (16:9 by default), `shape` (`rounded`), `fit` (`contain`, `cover`), `autoplay` (without sound), `loop`, `controls="none"`. It plays only while the user can see it. With a request of its own it has no controls. MP4 with H.264 and AAC plays everywhere, from a server that answers range requests, such as a storage service. It carries no cookie or token, as an `image`. |
| `avatar` * | `name` (its initials show without a picture, and it is read aloud), `src`, `asset`, `fallback-asset`, `fallback-icon` (as in `image`), `size` (`small`, `medium`, `large`) |
| `avatar-stack` * | Holds `avatar`s. `max` (5 by default; the rest become "+3"), `size` for all of them |
| `item` * | `title`, `subtitle`, `detail` (at the end of the row), `icon`, `tone="secondary"` (its only one, for a row that matters less, such as a message that was read), `selected`. Other children are ignored, except `leading`, `trailing` and `swipe-actions`. For more, register the whole row as a component. |
| `leading`, `trailing` | In an `item`: any elements in front of it, or at its end, such as an avatar, a `badge` or a `button` with its own request |
| `badge` * | Text inside, `tone`, `corner` (only in an `image`) |
| `chip` * | Text inside, `icon`, `tone`, `selected`. Larger than a `badge`, and fit to tap. |
| `banner` * | `tone`, `title`, `message`, `icon`. A `button` inside is its action. |
| `progress` * | `value` from 0 to 1. Without it, a spinner. |
| `countdown` | `seconds` that are left, `style` (`text`, `bar`), `total` seconds that fill the bar, `tone`, `label` for screen readers. Counts down by itself and at zero sends its request, once. The server has to check the time itself. |
| `empty` * | `title`, `message`, `icon`. `button`s inside go below the words. An `image` or a component of yours before them takes the icon's place. |

`tone` is `accent`, `secondary`, `success`, `warning` or `danger`.

`selected` on a `chip`, `card` or `item` makes it look chosen. Set it to `"false"` on the others, for screen readers. JSX
leaves out `false`, so write `selected={isChosen ? "true" : "false"}`. Add `select` to show the choice at the tap, before
the answer, and a `group` if only one of them can be selected. An error takes it back. What you answer wins, and a 204
keeps the choice.

## Actions

| Tag | Attributes |
| --- | --- |
| `button` * | `label` (always, since it is read aloud), `icon`, `badge`, `style` (`primary`, `secondary`, `outlined`, `plain`), `role="destructive"`, `placement`, `submit`, `disabled` |
| `menu` * | `label`, `icon`, `placement`. Holds `button`s. |
| `swipe-actions` | `edge` (`leading`, `trailing`). Holds `button`s. Works in any row of a list, also your own components. |

A button with `submit` sends a form, and the form says where. Of the control attributes it can have only `id`,
`confirm` and `loading-title`, unless it has its own method and address: then those and its `open`, `target` and `swap`
replace the form's.

`placement` is `primary`, `secondary`, `cancel`, `confirm`, `leading`, `bottom` or `title`.

## Inputs

All have `name`, `label`, `error`, `value` and `disabled`. A disabled one is not sent: put a `hidden` with the same name
next to it if the server needs its value. One with its own `post`, `put` or `patch` saves
itself when it changes. With `include="form"` too, it sends the whole form instead, so that the server can work
out other fields.

| Tag | Attributes |
| --- | --- |
| `form` * | Holds inputs, usually in a `list`. With `trigger="change"`, it sends its request whenever one of them changes. With `guard="Discard changes?"`, it asks that before the user closes a screen with unsaved changes. A control whose request makes the server close it, such as a Cancel that deletes a draft, asks the same with `guard="sheet"` (or `screen`, `root`). |
| `hidden` | `id`, `name`, `value`. Sent with its form, and takes no space. Users can read and change it, so check it on the server. |
| `text-field` * | `placeholder`, `kind` (`text`, `email`, `number`, `password`, `code`, `url`, `username`, `phone`), `country` (with `kind="phone"`, for numbers without a prefix, such as `US`; the server gets `+12125550123`), `max-length`, `autofocus`, `autocapitalize` (`none`, `sentences`, `words`, `characters`), `autocorrect` (`on`, `off`). The last two have good defaults for each kind. Holds `option`s to suggest, or gets them with `get`, `target="this"` and `swap="inner"`. An `option` here can have a request too, such as `get="/places/7"`, whose answer fills in other inputs with `<update target="#city" value="Boise"/>`. |
| `text-area` * | Several lines. `placeholder`, `min-lines` (3), `max-lines` (8), and all of `text-field` but `kind` |
| `date-field` * | `kind` (`date`, `time`, `datetime`), `min`, `max`, `placeholder`, `clearable`. Values are local, such as `2027-01-10T18:00`: the server applies the time zone. |
| `file-field` * | `accept` (such as `image/*,.pdf`), `max-size` in bytes, `max-pixels` for the longest side of an image, which is made smaller before it is sent, `placeholder`. The handler gets `files`, each with `field`, `name`, `type` and `content`. Raise the server's limit of 1 MB with `new HyperServer({ maxBodyBytes })`. Not kept when the app closes. With `upload="/uploads"`, the file goes straight to a storage service: that route answers with `<upload url={signedUrl} ref={key}><header name="Content-Type" value={type} /></upload>`, and the form then has `ref` as its value. A Flutter app must pass a `pickFile` function to its `HyperView`. |
| `toggle` * | |
| `picker` * | `style` (`menu`, `segmented`, `inline`, `chips`, `cards`). Holds `option`s with a `value` and `label`, and if needed a `detail`, an `icon` or `image`, and `disabled`. For a plan, a size or a time slot, `cards` and `chips` show all of that. |
| `multi-picker` * | `style` (`chips`, `cards`, for all options at once), `search`, `custom`, `max`, `placeholder`, `marker`. Holds `option`s. `value` is a list. Read what is sent with `form.getAll(name)`; it is empty when nothing is chosen. With `marker="extra-sent"`, `form.has("extra-sent")` tells that from a request without the picker. |
| `stepper` * | `min`, `max` |

## Maps

In a package of its own, which each client must add first: see the `add-component` skill. The server then needs
`import "hyper-native/map"` for the types.

| Tag | Attributes |
| --- | --- |
| `map` | `id`, `label`, `ratio` (1.5). Holds `pin`s, best in a `slot` so that `swap="inner"` can replace them, and a `fallback`. Shows all pins at first, and doesn't move when they change. |
| `pin` * | `latitude`, `longitude`, `title`, `selected`. Give it an `id`. Put a `list` of the same places next to the map. |

## Icons

- Media: `play`, `pause`, `stop`, `next`, `previous`, `volume`, `mute`, `microphone`, `headphones`, `music`, `video`, `camera`, `photo`
- Time: `clock`, `calendar`, `alarm`, `timer`, `history`
- Places: `home`, `pin`, `map`, `directions`, `globe`, `car`, `bus`, `train`, `plane`, `building`, `store`, `restaurant`, `bed`
- People: `person`, `people`, `person-add`, `phone`, `mail`, `message`, `share`, `thumbs-up`, `thumbs-down`
- Status: `check`, `check-circle`, `info`, `question`, `warning`, `error`, `lock`, `unlock`, `bell`, `flag`, `eye`, `eye-off`, `heart`, `heart-filled`, `star`, `star-filled`, `bookmark`, `bookmark-filled`, `trophy`, `bolt`, `flame`, `sun`, `moon`
- Commerce: `bag`, `cart`, `card`, `wallet`, `receipt`, `ticket`, `gift`, `tag`, `percent`, `truck`, `box`, `qr-code`
- Actions: `add`, `remove`, `edit`, `trash`, `close`, `back`, `forward`, `more`, `search`, `filter`, `sort`, `list`, `settings`, `refresh`, `download`, `upload`, `link`, `copy`, `document`, `folder`

Any other name shows a question mark until every client registers it, which needs a new build: see
the `add-component` skill.
