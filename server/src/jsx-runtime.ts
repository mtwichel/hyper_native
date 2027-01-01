/** Turns JSX into the protocol's XML. Text and attributes are always escaped. */

/** XML that is already safe to send, with gaps where async components are still loading. */
export class Markup {
  private parts: Part[];

  constructor(xml: string | Part[]) {
    this.parts = typeof xml === "string" ? [xml] : xml;
  }

  /** Only for markup without async components. For any other, use `render`. */
  get xml(): string {
    return this.parts.map((part) => {
      if (typeof part === "string") return part;
      throw new Error("This markup has an async component. Use `await markup.render()`.");
    }).join("");
  }

  /** The XML, once every async component in it has loaded. Fails with the first one that fails. */
  async render(): Promise<string> {
    const loaded = await Promise.all(this.parts.map(async (part) =>
      typeof part === "string" ? part : new Markup(render(await part)).render()));
    return loaded.join("");
  }

  toString() {
    return this.xml;
  }
}

export type Child = Markup | string | number | boolean | null | undefined | Child[];
type Part = string | Promise<Child>;
type Component = (props: any) => Markup | Promise<Markup>;
type Props = Record<string, unknown> & { children?: Child };

export const Fragment = (props: { children?: Child }) => new Markup(render(props.children));

export function jsx(tag: string | Component, props: Props, key?: string): Markup {
  if (typeof tag === "function") {
    const result = tag(props);
    if (!(result instanceof Promise)) return result;
    // Whoever renders it gets the error. Nobody does if the handler failed first, and Node would stop.
    result.catch(() => {});
    return new Markup([result]);
  }
  let attributes = "";
  for (const [name, value] of Object.entries(props)) {
    if (name === "children" || value === undefined || value === null || value === false) continue;
    attributes += ` ${name}="${escape(Array.isArray(value) ? value.join("\n") : String(value))}"`;
  }
  const children = render(props.children);
  return new Markup(children.length ? joined([`<${tag}${attributes}>`, ...children, `</${tag}>`]) : `<${tag}${attributes}/>`);
}
export const jsxs = jsx;
export const jsxDEV = jsx;

function render(child: Child): Part[] {
  if (child === null || child === undefined || typeof child === "boolean" || child === "") return [];
  if (Array.isArray(child)) return joined(child.flatMap(render));
  return child instanceof Markup ? child["parts"] : [escape(String(child))];
}

/** Text next to text becomes one part, so that markup without async components always is one. */
function joined(parts: Part[]): Part[] {
  const result: Part[] = [];
  for (const part of parts) {
    const last = result.length - 1;
    if (typeof part === "string" && typeof result[last] === "string") result[last] += part;
    else result.push(part);
  }
  return result;
}

function escape(text: string): string {
  return text
    // Characters XML 1.0 cannot carry, even escaped.
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    // Unescaped, these become spaces in an attribute.
    .replace(/\r\n?|\n/g, "&#10;")
    .replace(/\t/g, "&#9;");
}

type Open = "push" | "sheet" | "cover" | "replace" | "browser" | "auth";
type Swap = "outer" | "inner" | "append" | "prepend" | "before" | "after" | "delete" | "none";

/** What any element can carry. */
export interface Control {
  id?: string;
  get?: string;
  post?: string;
  put?: string;
  patch?: string;
  delete?: string;
  open?: Open;
  target?: `#${string}` | "this";
  swap?: Swap;
  trigger?: "tap" | "change" | "appear" | `every ${number}s` | `after ${number}s`;
  /** Asks first. With a `confirm-title`, this is the smaller text under it. */
  confirm?: string;
  "confirm-title"?: string;
  /** The name of the button that goes ahead. By default, the control's own `label`. */
  "confirm-label"?: string;
  "loading-title"?: string;
  close?: "screen" | "sheet" | "root";
  /** What the answer to its request may close. A form there with a `guard` and unsaved changes asks before anything is sent. */
  guard?: "screen" | "sheet" | "root";
  /** Sends every value of the form around it. */
  include?: "form";
  /** For `open="auth"`: what to ask this server for when the user is back. */
  callback?: `/${string}`;
  /** Text, or an absolute address, for the system's share sheet. Needs no request. */
  share?: string;
  /** An address to share, with the text or alone. A relative one is on this server. */
  "share-url"?: string;
  /** What a mail with it is about. */
  "share-subject"?: string;
  /** Text for the clipboard. Needs no request. */
  copy?: string;
  /**
   * `push` asks for permission to show notifications, with no request of its own. See `push` on `<app>`. `location` sends
   * where the user is along with the control's request, to about a kilometer, and `precise-location` as exactly as
   * the device can. The route has it as `location`. Not for a `get` that opens a screen.
   */
  ask?: "push" | "location" | "precise-location";
  /**
   * Has the device remind the user later, without the server. This is its id: another one with the same id takes its
   * place. It needs `remind-at` and `remind-title`, and a request that opens no screen. The route has `reminder`, which
   * says whether the user allowed it, and the device sets it if the answer is a success. Only if `device.canRemind`.
   */
  remind?: string;
  /** An instant, as `date.toISOString()` gives it. */
  "remind-at"?: string;
  "remind-title"?: string;
  "remind-message"?: string;
  /** What a tap on the reminder opens, as for a notification. */
  "remind-open"?: `/${string}`;
  /** The id of a reminder to remove, once the request has succeeded. */
  forget?: string;
  /** Turns it off: it sends nothing, and looks and sounds so. An input's value is left out of its form. */
  disabled?: boolean;
  children?: Child;
}

/** What can look chosen. */
interface Selectable {
  /** `"false"` tells a screen reader that it could be, but is not. The boolean `false` is not sent. */
  selected?: "true" | "false" | boolean;
  /** Shows it as selected from the tap on, or as not selected if it was, while its request runs. */
  select?: boolean;
  /** With `select`: of all on this screen with the same name, one is selected. */
  group?: string;
}

type Request = "get" | "post" | "put" | "patch" | "delete";
type Destination = "open" | "target" | "swap";
/**
 * Sends a form. With an address of its own, that and what comes with it stand in for the form's.
 * Without one, the form says where the answer goes.
 */
type Submit = Omit<Control, Request | Destination | "trigger" | "close" | "guard" | "include"> & {
  submit: string | true;
  trigger?: never;
  close?: never;
  guard?: never;
  include?: never;
} & (
    | { [name in Request | Destination]?: never }
    | (Pick<Control, Destination> & { [name in Request]: { [each in name]: string } }[Request])
  );

interface Field extends Control {
  name?: string;
  label?: string;
  error?: string;
}

/** What helps the user type. Anything left out depends on the `kind`. */
interface TextHints {
  value?: string;
  placeholder?: string;
  /** As JavaScript's `length` counts. */
  "max-length"?: number;
  autofocus?: boolean;
  autocapitalize?: "none" | "sentences" | "words" | "characters";
  autocorrect?: "on" | "off";
}

interface PictureSource {
  src?: string;
  /** A picture that is built into the app, under the name it was registered with. It comes before `src`. */
  asset?: string;
  /** What shows when there is no other picture: a built-in one, or else an icon. */
  "fallback-asset"?: string;
  "fallback-icon"?: string;
}

/** `floating` and `pinned` are for a main action, and keep the tab bar. */
type Placement = "primary" | "secondary" | "cancel" | "confirm" | "leading" | "bottom" | "floating" | "pinned" | "title";
/** What a `<theme>` can color: behind a screen, behind a row, the bars, what is on them, and what `tone` names. */
export type ThemeColor = "background" | "row" | "bar" | "on-bar" | Tone;
export type Tone = "accent" | "secondary" | "success" | "warning" | "danger";

export namespace JSX {
  export type Element = Markup;
  /** A tag, or a component, which may be async. */
  export type ElementType = keyof IntrinsicElements | Component;
  export interface ElementChildrenAttribute {
    children: {};
  }
  /** JSX keeps `key` for itself, so a component would never get it. This makes using one an error. */
  export type LibraryManagedAttributes<_, Props> =
    Props extends { key?: infer Key } ? (unknown extends Key ? Props : Omit<Props, "key"> & { key: never }) : Props;

  /** The core catalog. Add your own components by merging into this interface. */
  export interface IntrinsicElements {
    /**
     * `push` is where the app posts its token for notifications. `theme` is where it gets a `<theme>`, which
     * it saves. Without one it looks as it was built, so name it in every `<app>`.
     */
    app: { href?: string; start?: string; push?: string; theme?: string; children?: Child };
    /** Colors that replace the app's own. What is left out stays as the app was built. */
    theme: { children?: Child };
    /** `dark` is for dark mode, where `value` counts without it. Both are like `#7b4f2e`. */
    color: { name: ThemeColor; value: `#${string}`; dark?: `#${string}` };
    /** In an `app`: a place beside the tabs for something that stays, such as a player. Fill it with an `update`. */
    accessory: { id: string; children?: Child };
    tab: { id: string; title: string; icon: string; href: string; badge?: string | number };
    /** `tab` is the id of the tab that the screen belongs to, when it is opened by its address. */
    screen: {
      title?: string;
      "title-display"?: "large" | "inline";
      /** `overlay` lies on the picture that the screen begins with. */
      bar?: "hidden" | "overlay";
      tab?: string;
      children?: Child;
    };
    toolbar: { id?: string; children?: Child };
    search: Control & { name: string; placeholder?: string };
    response: { children?: Child };
    update: { target: `#${string}`; swap?: Swap; children?: Child; [attribute: string]: unknown };
    fallback: { children?: Child };

    column: Control & { spacing?: number; align?: "leading" | "center" | "trailing"; padding?: number };
    row: Control & { spacing?: number; align?: "top" | "center" | "bottom"; wrap?: boolean };
    card: Control & Selectable & { spacing?: number; padding?: number };
    /** Cards that scroll sideways. Without an `item-width`, each is as wide as it needs to be, up to 280. */
    carousel: Control & { label?: string; "item-width"?: number; spacing?: number; padding?: number };
    /** `plain` goes from edge to edge, without cards. */
    list: Control & { style?: "plain" };
    /** Cards in as many columns as fit, each at least `min-item-width` wide, which is 160 by default. */
    grid: Control & { "min-item-width"?: number; spacing?: number };
    /** With `collapsible`, a tap on the `header` opens and closes it. It starts closed, unless it is `expanded`. */
    section: Control & { header?: string; footer?: string; collapsible?: boolean; expanded?: boolean };
    /** A place to fill later. It draws only what is in it. It can fill itself after a time. */
    slot: { id: string; children?: Child } | (Control & { id: string; trigger: `after ${number}s` });
    spacer: {};
    divider: {};

    text: Control & {
      style?: "title" | "headline" | "body" | "subheadline" | "caption" | "quote";
      weight?: "regular" | "semibold" | "bold";
      tone?: Tone;
      /** What doesn't fit ends in "…". */
      "max-lines"?: number;
    };
    /** These only work inside `text`. */
    b: { children?: Child };
    i: { children?: Child };
    /** Struck through. */
    s: { children?: Child };
    code: { children?: Child };
    link: Control & { trigger?: "tap" };
    icon: Control & { name: string; size?: "small" | "medium" | "large"; tone?: Tone };
    /** A `badge` inside is in a corner of it, and a `progress` with a `value` along its lower edge. */
    image: Control & (PictureSource & { src: string } | PictureSource & { asset: string }) & {
      label?: string;
      ratio?: number;
      shape?: "rounded" | "circle";
      fit?: "cover" | "contain";
      zoom?: boolean;
    };
    /** Paused while it is out of view. The server of `src` must answer range requests, or Apple's devices don't play it. */
    video: Control & {
      src: string;
      /** A picture to show until it plays. */
      poster?: string;
      label?: string;
      /** Its width divided by its height. 16 to 9 by default. */
      ratio?: number;
      shape?: "rounded";
      fit?: "contain" | "cover";
      /** Starts by itself, and always without sound. */
      autoplay?: boolean;
      loop?: boolean;
      /** Leaves nothing to play or pause it with. */
      controls?: "none";
    };
    /** A code for a scanner. `code-128` is a barcode, for ASCII only. */
    "code-image": Control & { value: string; kind?: "qr" | "code-128"; label?: string };
    avatar: Control & PictureSource & { name: string; size?: "small" | "medium" | "large" };
    "avatar-stack": Control & { max?: number; size?: "small" | "medium" | "large" };
    /** With `tone="secondary"` it looks less important, such as a message that was read. */
    item: Control & Selectable & { title: string; subtitle?: string; detail?: string; icon?: string; tone?: "secondary" };
    /** What an `item` has in front, and at its end. */
    leading: { id?: string; children?: Child };
    trailing: { id?: string; children?: Child };
    /** `corner` is for one inside an `image`. */
    badge: Control & { tone?: Tone; corner?: "top-leading" | "top-trailing" | "bottom-leading" | "bottom-trailing" };
    chip: Control & Selectable & { icon?: string; tone?: Tone };
    banner: Control & { tone?: Tone; title?: string; message?: string; icon?: string };
    progress: Control & { value?: number };
    /** The time left, which goes down by itself. At zero it sends its request, once. */
    countdown: Omit<Control, "trigger"> & {
      /** Left now, not an hour of the day, since the user's clock can be wrong. */
      seconds: number;
      /** How many seconds fill the bar. Without it, `seconds`. */
      total?: number;
      style?: "text" | "bar";
      tone?: Tone;
      /** What a screen reader says before the time, instead of "Time left". It is not shown. */
      label?: string;
      children?: Child;
    };
    empty: Control & { title: string; message?: string; icon?: string };

    button: (Submit | (Control & { submit?: undefined })) & {
      label: string;
      icon?: string;
      badge?: string | number;
      style?: "primary" | "secondary" | "outlined" | "plain";
      role?: "destructive";
      placement?: Placement;
    };
    menu: Control & { label: string; icon?: string; placement?: Placement };
    "swipe-actions": { edge?: "leading" | "trailing"; children?: Child };

    /** With `trigger="change"`, it sends its request whenever an input in it changes. */
    form: Omit<Control, "guard"> & {
      /** Asked before the user closes the screen and loses changes in this form. */
      guard?: string;
    };
    /** Sent with its form, and not shown. Users can still read and change it. */
    hidden: { id?: string; name: string; value: string | number; disabled?: boolean };
    "text-field": Field & TextHints & {
      /** A `phone` number is sent as `+12125550123`. The handler still has to check that it is complete. */
      kind?: "text" | "email" | "number" | "password" | "code" | "url" | "username" | "phone";
      /** For `phone`: the country of a number without a prefix, such as `US`. */
      country?: string;
    };
    "text-area": Field & TextHints & { "min-lines"?: number; "max-lines"?: number };
    /** Values are local, such as `2027-01-10`, `18:00` or `2027-01-10T18:00`. The time zone is up to the server. */
    "date-field": Field & {
      kind?: "date" | "time" | "datetime";
      value?: string;
      min?: string;
      max?: string;
      placeholder?: string;
      clearable?: boolean;
    };
    /** Its form is sent as multipart, and the handler finds the file in `files`. */
    "file-field": Field & {
      /** What to show before the user chooses, such as the name of the file the server has. */
      value?: string;
      placeholder?: string;
      /** Types or endings, such as `image/*,.pdf`. A user can get around it. */
      accept?: string;
      /** In bytes. A larger file is refused on the device. */
      "max-size"?: number;
      /** The longest side that an image may have. A larger one is made smaller on the device, before `max-size` counts. */
      "max-pixels"?: number;
      /** Where to ask for an `<upload>`. The file goes there, and the form has only its `ref`. */
      upload?: string;
    };
    /** Where the app may send one file, with PUT. It answers the `upload` of a `file-field`. */
    upload: {
      /** Of a storage service, such as a signed URL. */
      url: string;
      /** What the form then has as the field's value. */
      ref: string;
      children?: Child;
    };
    /** A header that the storage service needs. The app leaves out `Cookie` and `Authorization`. */
    header: { name: string; value: string };
    toggle: Field & { value?: boolean };
    picker: Field & { value?: string; style?: "menu" | "segmented" | "inline" | "chips" | "cards" };
    /** `value` is a list, or has one value on each line. */
    "multi-picker": Field & {
      /** Shows every option, instead of a button that opens them. */
      style?: "chips" | "cards";
      value?: string | string[];
      search?: boolean;
      custom?: boolean;
      /** The name of a field that is sent as `true` with the choices, also when there are none. */
      marker?: string;
      max?: number;
      placeholder?: string;
    };
    /** Under a `text-field` it can have a request, which is sent when the user chooses it. */
    option: Pick<Control, Request | Destination | "id" | "include" | "disabled"> & {
      value: string;
      label: string;
      /** A few more words, such as a price. */
      detail?: string;
      icon?: string;
      /** The address of a picture, which comes before an icon. */
      image?: string;
    };
    stepper: Field & { value?: number; min?: number; max?: number };
  }
}
