# Changelog

What is new in each version, and what may change in an app that moves to it. The server and every client have the same
version, so move them together. The plugin's `upgrade` skill goes through this file for an app. Until 1.0, a new minor
version may break apps.

An app that is already installed keeps the client it was built with, whatever the server uses. Put a `<fallback>` in an element
that it may not know.

## Unreleased

### New

- **Theme from the server:** `<app theme="/theme">` names a route whose `<theme>` replaces the app's colors, with no new build (#49)
- **Video:** `<video>` plays a film or a silent, looping clip in all four clients
- **Looks:** a theme can set text sizes, the text on the accent, the shape of buttons (#77) and the colors of the bars (#72). `button` has `style="outlined"`, and `text` has `max-lines`. A SwiftUI `Theme` can be a plain constant (#53)
- **Disabled:** `disabled` on every control and input (#68)
- **Selected:** `selected` on `chip`, `card` and `item` (#69), and `select` with `group`, which shows the choice at the tap (#71)
- **Chips and cards:** `style="chips"` and `style="cards"` on `picker` and `multi-picker`, whose options can have a `detail`, `icon` and `image` (#70)
- **Later:** `trigger="after 20s"` (#61), and `<countdown>`, which acts when it runs out (#62)
- **Reminders:** a control can have the device remind the user, with no push service (#64)
- **Location:** `ask="location"` sends where the user is with a request, if they agree (#84)
- **Haptics and sound:** `haptic` and `sound` in `reply` (#85)
- **Icons:** 75 more built-in ones, in every client (#60)
- **Carousel and grid:** `<carousel>` scrolls cards sideways, and `<grid>` has as many columns as fit (#57, #58)
- **Sections:** `collapsible` ones open and close on the device (#75)
- **Lists from edge to edge:** `style="plain"` on `list` draws its rows as wide as the screen, without cards (#76)
- **Bar:** `bar="hidden"` on `screen` takes the bar away, and `bar="overlay"` lays it on the picture that a screen begins with (#73)
- **Main actions:** `placement="floating"` and `placement="pinned"` keep a button in reach above the tab bar (#74)
- **Own components in Compose:** `node.children` puts them in a layout of your own, also a lazy one (#57)
- **Images:** a `badge` or `progress` on top of one (#59), `asset` for a picture built into the app, and `fallback-asset` or `fallback-icon` for one that can't be loaded (#79)
- **Codes:** `<code-image>` draws a QR code or a barcode on the device (#86)
- **Phone numbers:** `kind="phone"` on a `text-field` (#78)
- **Previews and tests:** `HyperPreview`, or `preview` on the web, draws markup with your components and no server, and `SentRequests` has what its controls would send (#89)
- **Events:** `onEvent` tells the app about screens, controls and failed requests, for its own analytics (#66)
- **Something that stays:** `<accessory>` in `<app>` is by the tabs on every screen, such as a player (#63)
- **Maps:** `<map>` with pins that can be tapped, in a package of its own for each client (#87)
- **Payments:** a guide with an example for Stripe (#88)
- **The client's own words:** `words` beside the theme replaces what the client says by itself, also to a screen reader, such as in the
  user's language (#67)
- **Server without a port:** `app.fetch(request)` answers a standard `Request`, such as inside a Hono app (#54)
- **Not found:** `notFound` answers an address without a route, and a route can return `notFound()` (#82)
- **Log:** `log` replaces the server's log or turns it off (#52)
- **Headers:** `headers` in `reply` (#83)
- **Middleware values:** `ValueKey` and `request.values` hand something typed to a route, and a guide has sessions for visitors (#80)
- **Test client:** `TestClient` from `hyper-native/testing` opens screens, taps and fills in forms with no port (#55)
- **Check:** `hyper-native check` names each component and icon that the server has and a client lacks. New apps run it with `npm test` (#56)
- **Versions:** `npm run dev` in a new app says when the server and a client have different versions, and creating an app says when a newer release is out (#91)
- **Upgrading:** this changelog, and the plugin's `upgrade` skill (#90)

### Changes that may affect your app

- **Apps from before this version lack the new scripts.** *What to do:* in `package.json`, end `check` with
  `&& hyper-native check`, and put `hyper-native versions && ` before `INSPECT=1` in `dev`.
- **A known path with another method is a 405 with `Allow`, not a 404. A path that can't be decoded is a 400, not a 500.**
  `HEAD` answers as `GET` does, without the body (#81). *What to do:* change tests that expect the old status.
- **Compose and Flutter have the tabs at the side in a window of at least 600 by 480 dp** (#65). *What to do:* look at your screens on a tablet.
- **A swap that adds the first list or removes the last one keeps the rest of the screen,** with where it was scrolled to (#50). On
  iPhone, Mac and Android, what is below the edge of a screen without a list is now drawn, and `trigger="appear"` in it runs, only when
  the user scrolls there. *What to do:* move what has to start at once to the top of the screen. A component of your own on the
  Mac that asks for the bounds of `.scrollView` gets no height there, so measure something else.
- **Text in an iPhone or Mac list is no longer cut off after a swap** (#51). *What to do:* nothing.
- **An Android app that adds the map package needs a change in `settings.gradle.kts`** (#87). *What to do:* use `includeGroup` in place
  of `includeModule` there. Other apps need nothing.
- **Flutter uses `appBarTheme.backgroundColor`** (#72), which had no effect before. *What to do:* look at your bars if your theme has it.
- **A `picker` without a `value` starts with the first option that is not disabled** (#68). *What to do:* nothing, unless your own
  component has an option with `disabled`.
- **On iPhone a `card` on the page of a list is white, or dark gray in dark mode.** Before, it had the color of the page and couldn't be
  seen. *What to do:* nothing. A `row` color in your theme still counts.
- **On the web a `form` fills the width of the column it is in.** *What to do:* remove CSS that stretched it.
- **SwiftUI no longer looks up its own "Back", "Cancel", "Try again" and such in your app's string catalog** (#67). *What to do:* if you
  translated them there, pass them as `words`.
- **The server's log has no query** (#52). *What to do:* if you need it, give the server a `log` of your own, and keep secrets out.
- **`onError` also gets errors from middleware** (#54). Its request may have no user yet. *What to do:* handle that.
- **Middleware that changes `headers.cookie` no longer changes `cookies`,** which are read first. *What to do:* use `request.values`.
- **`RawRequest` and `Credentials` have new required fields,** `cookies` and `values`. *What to do:* add them in code that builds
  one by hand, such as a test.

## 0.3.0

### New

- **Photos:** `max-pixels` on a `file-field` makes a large photo smaller on the device, the right way up, before it is sent (#40)
- **Unsaved changes:** `guard` on a control asks the form's question before a request that makes the server close it (#41)
- **Suggestions:** an `option` under a `text-field` can have a request that fills in other inputs (#42)
- **Multi-picker:** `marker` tells "removed every choice" from "not sent" (#43)
- **Text:** `<s>`, `<code>` and `style="quote"`, and `Theme(bodyFont:)` on iPhone and Mac (#45)
- **Items:** `tone="secondary"` makes one look less important (#46)
- **Sharing:** `share-url` and `share-subject` (#47)

### Changes that may affect your app

- **An `<update>` with a `value` replaces what the user typed in that input.** Before, their draft stayed. *What to do:* leave
  `value` out of an `<update>` that should keep the draft.
- **An `item` has side padding only as a row of a list.** In a card or column it now lines up with the text around it (#38).
  Directly on a screen, it touches the edge on Android, Flutter and the web. *What to do:* put such an item in a `<list>`, or in a
  `<column padding={16}>`, and remove what made up for the double padding in a card.
- **On the web, items and columns fill the width of the column they are in** (#39). *What to do:* look at columns with `align`,
  and remove CSS that stretched them.
- **An error that `onError` answers with a status below 500 is no longer logged** (#44). *What to do:* call `console.error` in
  `onError` for those you want to see.
- **A component with a prop named `key` is a type error** (#48). It never got the value. *What to do:* rename the prop.

### Limits

- Images that the device can't read, such as HEIC in most browsers, are sent at full size. So are all photos from a Flutter desktop app.
- An animated WebP or PNG that is made smaller keeps only its first frame.

## 0.2.0

### New

- **A web client:** `hyper-native-web`, with addresses, links and the browser's back button. The server serves it with `hyper-native/web`.
- **Mac apps:** the SwiftUI client runs natively on macOS 15 or later.
- **Signing in:** cookies, bearer tokens, `auth` and `app.public` on the server, and `open="auth"` for a page in the browser (#9)
- **A cache on the device:** `cache` in `reply` opens screens at once, and without a connection
- **Layout:** `card`, `slot`, and `wrap` on a `row` (#28, #32). A list scrolls together with what is around it (#33)
- **Content:** `avatar`, `avatar-stack`, `banner` and `chip`, `leading` and `trailing` in an `item`, buttons and a picture in `empty`, `shape`, `fit` and `zoom` on an `image`, `<b>`, `<i>` and `<link>` in a `text` (#25 to #31)
- **Input:** `text-area`, `date-field`, `file-field`, `multi-picker` and `hidden`, suggestions and hints for typing in a `text-field`, an `error` on every input (#13 to #20, #22)
- **Forms:** `include="form"`, `trigger="change"` on a form, a submit button with its own address, and `guard` for unsaved changes (#21, #23)
- **Controls:** one inside another has its own taps (#24), `share` and `copy` need no request (#10), and a question can have a title and a named button (#34)
- **Replies:** `message`, `cookies`, `ask`, and `open` with a page in the browser (#8, #12, #34)
- **On the system:** links that open the app (#11), notifications (#12), and other schemes such as `mailto`, if the app lists them (#7)
- **Server:** async components (#5), `onError` (#4), `maxBodyBytes`, `files`, and `device` with the time zone, language and app version (#6)
- **Own components:** `icon`, `iconNamed`, `url`, `typingDelay` and `isRow` in every client (#37), a `Theme` in SwiftUI (#36)

### Changes that may affect your app

- **An app's own tag may have the name of a new one,** such as `card`, `avatar`, `chip`, `banner`, `slot` or `link`. Its view still
  wins, but TypeScript refuses other attributes. *What to do:* use the built-in one, or rename yours in every client.
- **A `submit` button no longer takes `trigger` or `close`, nor `open`, `target` or `swap` without a request of its
  own.** They did nothing, and are now type errors. *What to do:* put them on the form, or give the button its own address.
- **In Kotlin, the `token` of `HyperView` comes before its `transport`.** *What to do:* name the argument: `transport = …`.
- **The headers of a middleware's `RawResponse` may be lists, and its `body` may be bytes.** The `body` of a `RawRequest` is empty
  for a form with files. *What to do:* handle both in middleware that reads or changes them.
- **`Markup.xml` fails for markup with an async component.** *What to do:* use `await markup.render()`.
- **An empty `<response/>` to a `get` with `swap="inner"` empties its target.** Before, nothing changed. *What to do:* answer with
  the old content, or use `swap="none"`.
- **An error without markup now follows `Nav-Close`, `Nav-Tab` and `Nav-Open` too.** *What to do:* leave `close`, `tab` and `open`
  out of an error's `reply` unless they should happen.
- **A screen loads again when the app comes back after a minute or more.** *What to do:* make sure that a `get` changes nothing.
- **After a redirect, relative links start from the new address** on iOS, Android and Flutter. *What to do:* look at relative links
  on screens that you redirect to.
- **A control inside a tappable element gets its own taps.** Before, the outer one could get them. *What to do:* remove what
  worked around that.
- **Some text is no longer capitalized or corrected,** such as in an input with `kind="email"`. *What to do:* set
  `autocapitalize` and `autocorrect` where you want them.
- **A section with nothing to show takes no space,** and lines of a `text` in a centered column are centered.
- **`Hyper-Platform` can also be `macos` or `web`.** *What to do:* handle those where the server reads that header.
- **Flutter apps now have native code of the library and of the packages it needs.** *What to do:* stop the app and build it again.
  Hot restart is not enough.
- **An accent color in the asset catalog of an iOS app needs a build setting.** *What to do:* set
  `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor`, and use `.tint` and not `Color.accentColor` in your components.

## 0.1.0

The first release: a TypeScript server, and the SwiftUI, Compose and Flutter clients.
