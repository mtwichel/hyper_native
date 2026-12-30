/** Turns JSX into the protocol's XML. Text and attributes are always escaped. */

/** XML that is already safe to send. */
export class Markup {
  constructor(readonly xml: string) {}
  toString() {
    return this.xml;
  }
}

export type Child = Markup | string | number | boolean | null | undefined | Child[];
type Props = Record<string, unknown> & { children?: Child };

export const Fragment = (props: { children?: Child }) => new Markup(render(props.children));

export function jsx(tag: string | ((props: any) => Markup), props: Props, key?: string): Markup {
  if (typeof tag === "function") return tag(props);
  let attributes = "";
  for (const [name, value] of Object.entries(props)) {
    if (name === "children" || value === undefined || value === null || value === false) continue;
    attributes += ` ${name}="${escape(String(value))}"`;
  }
  const children = render(props.children);
  return new Markup(children ? `<${tag}${attributes}>${children}</${tag}>` : `<${tag}${attributes}/>`);
}
export const jsxs = jsx;
export const jsxDEV = jsx;

function render(child: Child): string {
  if (child === null || child === undefined || typeof child === "boolean") return "";
  if (Array.isArray(child)) return child.map(render).join("");
  return child instanceof Markup ? child.xml : escape(String(child));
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

type Open = "push" | "sheet" | "cover" | "replace" | "browser";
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
  trigger?: "tap" | "change" | "appear" | `every ${number}s`;
  confirm?: string;
  "loading-title"?: string;
  close?: "screen" | "sheet" | "root";
  children?: Child;
}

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

type Placement = "primary" | "secondary" | "cancel" | "confirm" | "leading" | "bottom" | "title";
type Tone = "accent" | "secondary" | "success" | "warning" | "danger";

export namespace JSX {
  export type Element = Markup;
  export interface ElementChildrenAttribute {
    children: {};
  }

  /** The core catalog. Add your own components by merging into this interface. */
  export interface IntrinsicElements {
    app: { href?: string; children?: Child };
    tab: { id: string; title: string; icon: string; href: string; badge?: string | number };
    screen: { title?: string; "title-display"?: "large" | "inline"; children?: Child };
    toolbar: { id?: string; children?: Child };
    search: Control & { name: string; placeholder?: string };
    response: { children?: Child };
    update: { target: `#${string}`; swap?: Swap; children?: Child; [attribute: string]: unknown };
    fallback: { children?: Child };

    column: Control & { spacing?: number; align?: "leading" | "center" | "trailing"; padding?: number };
    row: Control & { spacing?: number; align?: "top" | "center" | "bottom" };
    list: Control;
    section: Control & { header?: string; footer?: string };
    spacer: {};
    divider: {};

    text: Control & {
      style?: "title" | "headline" | "body" | "subheadline" | "caption";
      weight?: "regular" | "semibold" | "bold";
      tone?: Tone;
    };
    icon: Control & { name: string; size?: "small" | "medium" | "large"; tone?: Tone };
    image: Control & { src: string; label?: string; ratio?: number };
    item: Control & { title: string; subtitle?: string; detail?: string; icon?: string };
    badge: Control & { tone?: Tone };
    progress: Control & { value?: number };
    empty: Control & { title: string; message?: string; icon?: string };

    button: Control & {
      label: string;
      icon?: string;
      badge?: string | number;
      style?: "primary" | "secondary" | "plain";
      role?: "destructive";
      placement?: Placement;
      submit?: string | true;
      disabled?: boolean;
    };
    menu: Control & { label: string; icon?: string; placement?: Placement };
    "swipe-actions": { edge?: "leading" | "trailing"; children?: Child };

    form: Control;
    "text-field": Field & TextHints & { kind?: "text" | "email" | "number" | "password" | "code" | "url" | "username" };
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
    toggle: Field & { value?: boolean };
    picker: Field & { value?: string; style?: "menu" | "segmented" | "inline" };
    option: { value: string; label: string };
    stepper: Field & { value?: number; min?: number; max?: number };
  }
}
