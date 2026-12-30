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
    .replace(/\n/g, "&#10;");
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
  /** Sends every value of the form around it. */
  include?: "form";
  children?: Child;
}

type Request = "get" | "post" | "put" | "patch" | "delete";
type Destination = "open" | "target" | "swap";
/**
 * Sends a form. With an address of its own, that and what comes with it stand in for the form's.
 * Without one, the form says where the answer goes.
 */
type Submit = Omit<Control, Request | Destination | "trigger" | "close" | "include"> & {
  submit: string | true;
  trigger?: never;
  close?: never;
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

    button: (Submit | (Control & { submit?: undefined })) & {
      label: string;
      icon?: string;
      badge?: string | number;
      style?: "primary" | "secondary" | "plain";
      role?: "destructive";
      placement?: Placement;
      disabled?: boolean;
    };
    menu: Control & { label: string; icon?: string; placement?: Placement };
    "swipe-actions": { edge?: "leading" | "trailing"; children?: Child };

    /** With `trigger="change"`, it sends its request whenever an input in it changes. */
    form: Control & {
      /** Asked before the user closes the screen and loses changes in this form. */
      guard?: string;
    };
    /** Sent with its form, and not shown. Users can still read and change it. */
    hidden: { id?: string; name: string; value: string | number };
    "text-field": Field & { value?: string; placeholder?: string; kind?: "text" | "email" | "number" | "password" };
    toggle: Field & { value?: boolean };
    picker: Field & { value?: string; style?: "menu" | "segmented" | "inline" };
    option: { value: string; label: string };
    stepper: Field & { value?: number; min?: number; max?: number };
  }
}
