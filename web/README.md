# hyper-native-web

The web client of [hyper_native](https://github.com/mtwichel/hyper_native): a server answers with
markup, and this draws it. Plain TypeScript and HTML elements, with no framework and no dependencies.

```ts
import { h, mount, Registry } from "hyper-native-web";
import "hyper-native-web/style.css";

const registry = new Registry("shop/1")
  .component("price-tag", (node) => h("strong", {}, node.string("amount")));

mount(document.body, { registry });
```

Pass `version` and `build` too, if the server should know which page it is talking to.

Bundle that with any bundler, and serve it with `web` from `hyper-native/web`, so that the page and the
screens share one address.

To open a screen from the page's own code, pass `controller: hyper`, a `new HyperController()`, and call
`hyper.open("/orders/7")`.

## Components

A component is a function that gets a `node` and returns an HTML element. It runs again when the server
changes the element. To keep the same HTML element instead, for an animation or a framework, return
`{ element, update, remove }`. This is React:

```tsx
function react(View: (props: { node: Node }) => ReactNode): Component {
  return (node) => {
    const element = document.createElement("div");
    const root = createRoot(element);
    const update = () => root.render(<View node={node} />);
    update();
    return { element, update, remove: () => root.unmount() };
  };
}
registry.component("trip-map", react(TripMap));
```

| `node` | |
| --- | --- |
| `string`, `number`, `boolean`, `url`, `icon` | An attribute, by name |
| `iconNamed(name)` | A registered icon |
| `isRow` | Whether it is a row of a list itself |
| `text` | The text inside |
| `fill(container)` | Draws the elements inside this one into `container` |
| `nodes(tag)` | The elements with a tag inside this one, for a component that draws them itself. Each is a `node` too. |
| `perform()`, `isBusy`, `isTappable` | Runs what the server gave it to do, whether that is running, and whether there is any |
| `words` | [The client's own words](../docs/words.md), in the language that the page gave |
| `value`, `enter(value, delay)` | For an input, registered with `registry.input`. `Node.typingDelay` is the delay of `text-field`. |

If the server gives a component something to do, all of it becomes a link or a button. Register it with
`{ handlesTaps: true }` to call `node.perform()` yourself.

`h(tag, attributes, ...children)` makes an HTML element. Text is always only text.

`preview(host, markup, { registry, sent })` draws a piece of markup without a server, for tests and tools such as Storybook.
[More about previews and tests](../docs/own-components.md#see-it-while-you-write-it)

## Links to other apps

`mount(document.body, { registry, schemes: ["mailto", "webcal"] })` lets the server's `open="browser"` use
these besides `http` and `https`. Schemes that run code, such as `javascript`, are never allowed.

## What happens in it

`mount(document.body, { registry, onEvent })` tells `onEvent` when a screen shows, a control is used and a request fails, for your own
analytics. [What is in an event](../docs/events.md).

## Looks

Set `--hyper-accent`, `--hyper-background` and the others at the top of `style.css` on `:root`. The
library's own rules are in the cascade layer `hyper`, so any rule of yours outside a layer wins.

The server can replace the colors with a [`<theme>`](../docs/protocol.md#the-theme). They are set on the `<html>` element itself, where they win
over your style sheet, and are kept in `localStorage`.

Browsers from 2024 or later: Chrome 125, Safari 17.5, Firefox 126.
