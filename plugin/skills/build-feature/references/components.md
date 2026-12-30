# Built-in tags

The types are in `node_modules/hyper-native/jsx-runtime.d.ts`, so `npm run check` catches a wrong
name or value. A false or undefined attribute is not sent. Every tag marked * can also carry a
control: `id`, `get`/`post`/`put`/`patch`/`delete`, `open`, `target`, `swap`, `trigger`,
`confirm`, `loading-title`, `close`, `include`.

## Structure

| Tag | Attributes |
| --- | --- |
| `app` | Holds `tab`s. For an app without tabs, `href` is its first screen. |
| `tab` | `id`, `title`, `icon`, `href`, `badge`. Use two to five. |
| `screen` | `title`, `title-display` (`large`, `inline`) |
| `toolbar` | Holds `button`s and `menu`s with a `placement` |
| `search` * | `name`, `placeholder` |
| `response`, `update`, `fallback` | See the protocol |

## Layout

| Tag | Attributes |
| --- | --- |
| `column` * | `spacing`, `align` (`leading`, `center`, `trailing`), `padding` |
| `row` * | `spacing`, `align` (`top`, `center`, `bottom`). Not for a `text-field`, which takes the full width. |
| `list` * | Each child is a row, or a `section` |
| `section` * | `header`, `footer` |
| `spacer`, `divider` | |

## Content

| Tag | Attributes |
| --- | --- |
| `text` * | `style` (`title`, `headline`, `body`, `subheadline`, `caption`), `weight` (`regular`, `semibold`, `bold`), `tone` |
| `icon` * | `name`, `size` (`small`, `medium`, `large`), `tone` |
| `image` * | `src`, `label` (read aloud), `ratio` (width divided by height) |
| `item` * | `title`, `subtitle`, `detail` (at the end of the row), `icon`. **Draws only these**: other children are ignored, except `swipe-actions`. For more, register the whole row as a component. |
| `badge` * | Text inside, `tone` |
| `progress` * | `value` from 0 to 1. Without it, a spinner. |
| `empty` * | `title`, `message`, `icon` |

`tone` is `accent`, `secondary`, `success`, `warning` or `danger`.

## Actions

| Tag | Attributes |
| --- | --- |
| `button` * | `label` (always, since it is read aloud), `icon`, `badge`, `style` (`primary`, `secondary`, `plain`), `role="destructive"`, `placement`, `submit`, `disabled` |
| `menu` * | `label`, `icon`, `placement`. Holds `button`s. |
| `swipe-actions` | `edge` (`leading`, `trailing`). Holds `button`s. Works in any row of a list, also your own components. |

A button with `submit` sends a form, and the form says where. Of the control attributes it can have only `id`,
`confirm` and `loading-title`, unless it has its own method and address: then those and its `open`, `target` and `swap`
replace the form's.

`placement` is `primary`, `secondary`, `cancel`, `confirm`, `leading`, `bottom` or `title`.

## Inputs

All have `name`, `label`, `error` and `value`. One with its own `post`, `put` or `patch` saves
itself when it changes. With `include="form"` too, it sends the whole form instead, so that the server can work
out other fields.

| Tag | Attributes |
| --- | --- |
| `form` * | Holds inputs, usually in a `list`. With `trigger="change"`, it sends its request whenever one of them changes. With `guard="Discard changes?"`, it asks that before the user closes a screen with unsaved changes. |
| `hidden` | `id`, `name`, `value`. Sent with its form, and takes no space. Users can read and change it, so check it on the server. |
| `text-field` * | `placeholder`, `kind` (`text`, `email`, `number`, `password`) |
| `toggle` * | |
| `picker` * | `style` (`menu`, `segmented`, `inline`). Holds `option`s with a `value` and `label`. |
| `stepper` * | `min`, `max` |

## Icons

`add`, `back`, `bag`, `card`, `check`, `close`, `edit`, `filter`, `heart`, `heart-filled`, `home`,
`info`, `more`, `person`, `question`, `receipt`, `search`, `settings`, `share`, `trash`.

Any other name shows a question mark until every client registers it, which needs a new build: see
the `add-component` skill.
