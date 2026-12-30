# Built-in tags

The types are in `node_modules/hyper-native/jsx-runtime.d.ts`, so `npm run check` catches a wrong
name or value. A false or undefined attribute is not sent. Every tag marked * can also carry a
control: `id`, `get`/`post`/`put`/`patch`/`delete`, `open`, `target`, `swap`, `trigger`,
`confirm`, `loading-title`, `close`.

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

`placement` is `primary`, `secondary`, `cancel`, `confirm`, `leading`, `bottom` or `title`.

## Inputs

All have `name`, `label`, `error` and `value`. One with its own `post`, `put` or `patch` saves
itself when it changes.

| Tag | Attributes |
| --- | --- |
| `form` * | Holds inputs, usually in a `list` |
| `text-field` * | `placeholder`, `kind` (`text`, `email`, `number`, `password`, `code`, `url`, `username`), `max-length`, `autofocus`, `autocapitalize` (`none`, `sentences`, `words`, `characters`), `autocorrect` (`on`, `off`). The last two have good defaults for each kind. Holds `option`s to suggest, or gets them with `get`, `target="this"` and `swap="inner"`. |
| `text-area` * | Several lines. `placeholder`, `min-lines` (3), `max-lines` (8), and all of `text-field` but `kind` |
| `date-field` * | `kind` (`date`, `time`, `datetime`), `min`, `max`, `placeholder`, `clearable`. Values are local, such as `2027-01-10T18:00`: the server applies the time zone. |
| `toggle` * | |
| `picker` * | `style` (`menu`, `segmented`, `inline`). Holds `option`s with a `value` and `label`. |
| `multi-picker` * | `search`, `custom`, `max`, `placeholder`. Holds `option`s. `value` is a list. Read what is sent with `form.getAll(name)`; it is empty when nothing is chosen. |
| `stepper` * | `min`, `max` |

## Icons

`add`, `back`, `bag`, `card`, `check`, `close`, `edit`, `filter`, `heart`, `heart-filled`, `home`,
`info`, `more`, `person`, `question`, `receipt`, `search`, `settings`, `share`, `trash`.

Any other name shows a question mark until every client registers it, which needs a new build: see
the `add-component` skill.
