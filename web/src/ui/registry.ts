import type { HyperApp } from "../core/app.ts";
import type { HyperElement } from "../core/element.ts";
import type { Screen } from "../core/navigation.ts";
import type { Option } from "../core/options.ts";
import type { Words } from "../core/words.ts";
import { registerCore } from "./components.ts";
import { svgIcon } from "./dom.ts";
import { coreIcons } from "./icons.ts";
import { typingDelay } from "./inputs.ts";
import { drawn, keyed, type Keyed } from "./slot.ts";
import type { Children } from "./view.ts";
import { warn } from "./warning.ts";

/** A component that keeps its HTML element when the server changes it. */
export interface Drawn {
  element: HTMLElement | SVGElement;
  /** Shows what `node` holds now. Without it, the component is drawn anew after every change. */
  update?: (node: Node) => void;
  /** Runs when the component has left the page. */
  remove?: () => void;
}

/** Draws an element. Anything that ends up as an HTML element works, so any framework does too. */
export type Component = (node: Node) => HTMLElement | SVGElement | Drawn;

/** The components the server can name. */
export class Registry {
  readonly catalogs: string[];
  /** Each input's value when the server gave none. */
  readonly inputs = new Map<string, (element: HyperElement) => string>();
  /** Whether the app has a `grid` of its own, which is then no list. */
  hasOwnGrid = false;
  readonly sounds = new Map<string, string>();
  private components = new Map<string, { draw: Component; handlesTaps: boolean }>();
  private icons = new Map(Object.entries(coreIcons));
  private images = new Map<string, string>();

  /**
   * Starts with the core catalog. `catalog` names yours, such as `coffee/1`, so the server can
   * tell which components this version of the app has.
   */
  constructor(catalog?: string) {
    this.catalogs = ["core/1", ...(catalog ? [catalog] : [])];
    registerCore(this);
    this.hasOwnGrid = false;
  }

  /**
   * Draws a tag with a component of yours.
   *
   * If the server gives the element something to do, the whole component becomes a link or a
   * button. Pass `handlesTaps` to call `node.perform()` yourself instead.
   */
  component(tag: string, draw: Component, { handlesTaps = false } = {}) {
    this.components.set(tag, { draw, handlesTaps });
    if (tag === "grid") this.hasOwnGrid = true;
    return this;
  }

  /**
   * Draws a tag that has a value, sent with the form it is in. Use `node.value`.
   *
   * `initial` is its value when the server gave none.
   */
  input(tag: string, draw: Component, initial: (element: HyperElement) => string = () => "") {
    this.inputs.set(tag, initial);
    return this.component(tag, draw, { handlesTaps: true });
  }

  /** `path` is the path data of a 24 by 24 SVG. */
  icon(name: string, path: string) {
    this.icons.set(name, path);
    return this;
  }

  /**
   * Names a picture that is built into the app. `address` is what importing the file gives: its address, or with
   * esbuild's `dataurl` loader the picture itself.
   */
  image(name: string, address: string) {
    this.images.set(name, address);
    return this;
  }

  imageNamed(name: string) {
    return this.images.get(name);
  }

  /** A sound the server can name. `url` is that of the file. */
  sound(name: string, url: string) {
    this.sounds.set(name, url);
    return this;
  }

  lookUp(tag: string) {
    return this.components.get(tag);
  }

  /** The icon with a name, or a question mark if this version of the app lacks it. */
  iconNamed(name: string | undefined): SVGElement | undefined {
    return name === undefined ? undefined : svgIcon(this.icons.get(name) ?? this.icons.get("question")!);
  }
}

/** What everything on the page shares. */
export interface Context {
  app: HyperApp;
  registry: Registry;
  isDebug: boolean;
  /** Of the words that the page is drawn with. What is drawn is drawn again when it changes. */
  wordsKey: string;
  /** Run after every change of what is on the page, such as of the screen in front. */
  watchers: Set<() => void>;
}

/** What a component gets: its element, and the one thing it can do. Always up to date. */
export class Node {
  constructor(
    public element: HyperElement,
    readonly screen: Screen,
    readonly context: Context,
    /** Whether it is a row of a list itself, rather than inside one. */
    readonly isRow = false,
    private children?: Children,
  ) {}

  /** What the client itself says, such as `words.retry`, in the words that the app gave to `mount`. */
  get words(): Words {
    return this.context.app.words;
  }

  string(name: string): string | undefined {
    return this.element.get(name);
  }
  number(name: string): number | undefined {
    const text = this.element.get(name);
    const number = text?.trim() ? Number(text) : NaN;
    return Number.isFinite(number) ? number : undefined;
  }
  boolean(name: string) {
    return this.element.get(name) === "true";
  }
  get text() {
    return this.element.text;
  }
  /** Resolves an address against the screen's own. Undefined unless it is `http` or `https`. */
  url(name: string): URL | undefined {
    const url = URL.parse(this.element.get(name) ?? "", this.screen.url);
    return this.element.get(name) !== undefined && url && /^https?:$/.test(url.protocol) ? url : undefined;
  }
  /** The icon that an attribute names, or a question mark if this version of the app lacks it. */
  icon(name: string) {
    return this.context.registry.iconNamed(this.element.get(name));
  }
  /** The same for a name of your own. */
  iconNamed(name: string): SVGElement {
    return this.context.registry.iconNamed(name)!;
  }

  /** The address of the built-in picture that an attribute names. Undefined if this version of the app lacks it. */
  image(name: string): string | undefined {
    const asset = this.element.get(name);
    if (asset === undefined) return undefined;
    const address = this.context.registry.imageNamed(asset);
    if (address === undefined) warn(this.context, `No picture is registered as "${asset}", for the ${name} of <${this.element.tag}>.`);
    return address;
  }

  /** Whether this element's request is running. */
  get isBusy() {
    return this.screen.busy.has(this.element.uid);
  }

  /** Whether the server has turned this element off. It then looks so, and does nothing, without any code. */
  get isDisabled() {
    return this.element.isDisabled;
  }

  /** Whether this element is chosen, also if only the user has said so and the server has yet to answer. */
  get isSelected() {
    return this.screen.guesses.isSelected(this.element);
  }

  /** Whether it says so either way. */
  get isSelectable() {
    return this.element.get("selected") !== undefined || this.element.selectsItself;
  }

  /** Runs what the server gave this element to do. */
  perform() {
    void this.context.app.tap(this.element, this.screen);
  }

  /**
   * Draws the elements inside this one into `container`, and keeps them up to date. Call it in `update` too.
   * With several containers, a `prefix` for each keeps their elements apart.
   */
  fill(container: HTMLElement, elements: readonly HyperElement[] = this.element.children, prefix = "") {
    this.children?.fill(container, elements, { prefix });
  }

  /** The same for rows of a list. `prefix` keeps those of different groups apart. */
  fillRows(container: HTMLElement, elements: readonly HyperElement[], prefix: string) {
    this.fillKeyedRows(container, keyed(elements), prefix);
  }
  /** The same with keys, for a part of a longer list. */
  fillKeyedRows(container: HTMLElement, rows: readonly Keyed[], prefix: string) {
    this.children?.fillKeyed(container, rows, { areRows: true, prefix });
  }

  /** The same for the parts of a sentence. */
  fillInline(container: HTMLElement) {
    this.children?.fill(container, this.element.children, { isInline: true });
  }

  /** Whether a tap on it does something. */
  get isTappable() {
    return this.element.isTappable;
  }
  /**
   * The elements with a tag inside this one, also in a `slot`, for a component that draws them itself, such as
   * the pins of a map. Each can do what the server gave it.
   */
  nodes(tag: string): Node[] {
    return drawn(this.element.children).filter((child) => child.tag === tag).map((child) => this.at(child));
  }

  /** The same for another element of this screen. */
  at(element: HyperElement) {
    return new Node(element, this.screen, this.context);
  }

  /** An input's value, as the server will get it. */
  get value() {
    return this.context.app.value(this.element, this.screen);
  }
  set value(value: string) {
    this.enter(value);
  }
  /** The file the user chose, in a component that takes the place of `file-field`. Its `value` is the name. */
  get file(): File | undefined {
    return this.screen.files.get(this.element.uid);
  }
  /** Chooses another file, unless it is larger than `max-size`, or none. An image is made to fit `max-pixels` first. */
  pick(file: File | undefined) {
    this.context.app.pick(file, this.element, this.screen);
  }
  /** How much of the file has been sent, from 0 to 1. Undefined while it is not being sent. */
  get progress(): number | undefined {
    return this.screen.progress.get(this.element.uid);
  }

  /** How long `text-field` waits for the next key, in milliseconds. */
  static readonly typingDelay = typingDelay;

  /** Sets the value to a suggestion of this element's. */
  fillIn(value: string) {
    this.context.app.fillIn(value, this.element, this.screen);
  }
  /** The same with one of its options, whose request is sent if it has one. */
  chooseOption(option: Option) {
    this.context.app.choose(option, this.element, this.screen);
  }
  /** Sets the value, and waits `delay` milliseconds for another one before it saves itself. */
  enter(value: string, delay = 0) {
    this.context.app.enter(value, this.element, this.screen, delay);
  }
}
