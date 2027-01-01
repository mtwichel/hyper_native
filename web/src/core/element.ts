import { delayOf } from "./timers.ts";

/** One tag from the server. It never changes: a swap makes a new tree around the parts that stay. */
export class HyperElement {
  private static lastUid = 0;

  private constructor(
    readonly tag: string,
    readonly attributes: Readonly<Record<string, string>>,
    readonly children: readonly HyperElement[],
    readonly text: string,
    /**
     * Different for every element ever parsed, so state kept under it (a draft, a running
     * request) goes away when the server replaces the element.
     */
    readonly uid: number,
  ) {}

  /** Throws a `ProtocolError` if `xml` is not one XML element. */
  static parse(xml: string): HyperElement {
    const parsed = new DOMParser().parseFromString(xml, "application/xml");
    const error = parsed.querySelector("parsererror");
    if (error) throw new ProtocolError(error.textContent ?? "The markup is not XML.");
    return HyperElement.from(parsed.documentElement);
  }

  /** The tag of plain words among the markup inside a `text`, where their order matters. */
  static readonly words = "#text";

  private static from(xml: Element, isInText = false): HyperElement {
    // Without a prototype, so that `constructor` is not an attribute of everything.
    const attributes: Record<string, string> = Object.create(null);
    for (const { name, value } of xml.attributes) attributes[name] = value;
    const isText = xml.nodeName === "text";
    const keepsWords = (isInText || isText) && xml.children.length > 0;
    const children: HyperElement[] = [];
    let text = "";
    for (const node of xml.childNodes) {
      const isWords = node.nodeType === 3 || node.nodeType === 4;
      if (node.nodeType === 1) children.push(HyperElement.from(node as Element, isInText || isText));
      else if (isWords && keepsWords) children.push(new HyperElement(HyperElement.words, {}, [], node.nodeValue ?? "", ++HyperElement.lastUid));
      else if (isWords) text += node.nodeValue;
    }
    return new HyperElement(
      xml.nodeName, attributes, isText ? HyperElement.trimmed(children) : children,
      isInText ? text : text.trim(), ++HyperElement.lastUid,
    );
  }

  /** Drops the space at both ends of a `text`, and keeps what is between its parts. */
  private static trimmed(children: HyperElement[]) {
    return children.map((child, index) => {
      if (child.tag !== HyperElement.words) return child;
      let { text } = child;
      if (index === 0) text = text.trimStart();
      if (index === children.length - 1) text = text.trimEnd();
      return child.with({ text });
    }).filter((child) => child.tag !== HyperElement.words || child.text);
  }

  get(name: string): string | undefined {
    return this.attributes[name];
  }
  get id() {
    return this.attributes.id as string | undefined;
  }

  with(change: { attributes?: Record<string, string>; children?: readonly HyperElement[]; text?: string }) {
    const { attributes = this.attributes, children = this.children, text = this.text } = change;
    return new HyperElement(this.tag, attributes, children, text, this.uid);
  }

  /** The first match, from this element down. */
  first(matches: (element: HyperElement) => boolean): HyperElement | undefined {
    if (matches(this)) return this;
    for (const child of this.children) {
      const found = child.first(matches);
      if (found) return found;
    }
  }

  // Controls

  /** The method and the address. */
  get request(): { method: string; address: string } | undefined {
    for (const method of ["get", "post", "put", "patch", "delete"]) {
      const address = this.attributes[method];
      if (address !== undefined) return { method: method.toUpperCase(), address };
    }
  }
  get open() {
    return oneOf(openStyles, this.attributes.open);
  }
  /** Whether it opens a page for signing in. */
  get isSignIn() {
    return this.attributes.open === "auth";
  }
  get close() {
    return oneOf(closeScopes, this.attributes.close);
  }
  /** What the answer to its request may close, which has to be asked about first. */
  get guard() {
    const isPlain = this.tag !== "form" && this.request && !this.close && this.attributes.submit === undefined;
    return isPlain ? oneOf(closeScopes, this.attributes.guard) : undefined;
  }
  /** Whether it has something for the system's share sheet, with no request. */
  get isShared() {
    return this.attributes.share !== undefined || this.attributes["share-url"] !== undefined;
  }
  /** Whether it gives something to the system, with no request. */
  get isHandedOver() {
    return this.isShared || this.attributes.copy !== undefined;
  }
  get asksForPush() {
    return this.attributes.ask === "push";
  }
  /** How often, in milliseconds, for `every 5s`. `delayOf` says how long for `after 20s`. */
  get trigger(): "tap" | "change" | "appear" | "after" | number | undefined {
    const text = this.attributes.trigger;
    if (text === "tap" || text === "change" || text === "appear") return text;
    if (delayOf(this) !== undefined) return "after";
    const seconds = Number(/^every (\d+(?:\.\d+)?)s$/.exec(text ?? "")?.[1]);
    return seconds >= 0.5 ? Math.round(seconds * 1000) : undefined;
  }
  /** Whether a tap on this element does something. */
  get isTappable() {
    const { trigger } = this;
    if ((trigger !== undefined && trigger !== "tap") || this.tag === "form" || this.tag === "countdown") return false;
    return this.request !== undefined || this.close !== undefined || this.isHandedOver || this.asksForPush || this.attributes.submit !== undefined;
  }

  /** Whether the server has turned it off. That goes for nothing inside it. */
  get isDisabled() {
    return this.attributes.disabled === "true";
  }

  /** Whether the server says that it is chosen. */
  get isSelected() {
    return this.attributes.selected === "true";
  }

  /** Whether it shows that it is selected before the server has answered. */
  get selectsItself() {
    return this.attributes.select === "true" && this.request !== undefined;
  }

  /** What to ask before this control runs. Without a `button`, that says OK in the words of the app. */
  get question(): { title: string; message?: string; button?: string } | undefined {
    const { confirm, "confirm-title": title, "confirm-label": button = this.attributes.label } = this.attributes;
    if (title) return { title, message: confirm, button };
    return confirm === undefined ? undefined : { title: confirm, button };
  }

  // Swaps

  /**
   * This tree with content placed at the first match, or undefined if there was none.
   *
   * The root itself can be filled but not replaced or removed.
   */
  swap(target: Target, style: SwapStyle, content: readonly HyperElement[]): HyperElement | undefined {
    if (target(this)) return this.fill(style, content);
    return this.changeOne((child) => {
      if (!target(child)) {
        const swapped = child.swap(target, style, content);
        return swapped && [swapped];
      }
      switch (style) {
        case "outer": return content;
        case "before": return [...content, child];
        case "after": return [child, ...content];
        case "delete": return [];
        default: return [child.fill(style, content)!];
      }
    });
  }

  private fill(style: SwapStyle, content: readonly HyperElement[]) {
    switch (style) {
      case "inner": return this.with({ children: content, text: "" });
      case "append": return this.with({ children: [...this.children, ...content] });
      case "prepend": return this.with({ children: [...content, ...this.children] });
      case "none": return this;
    }
  }

  /** Applies an `<update>` found in a response. Undefined if its target isn't here. */
  apply(update: HyperElement): HyperElement | undefined {
    const target = parseTarget(update.get("target"), update);
    if (!target) return;
    const style = oneOf(swapStyles, update.get("swap"));
    if (update.children.length || style) return this.swap(target, style ?? "outer", update.children);
    return this.setAttributes(target, update);
  }

  private setAttributes(target: Target, update: HyperElement): HyperElement | undefined {
    if (target(this)) return this.withAttributesOf(update);
    return this.changeOne((child) => {
      const changed = child.setAttributes(target, update);
      return changed && [changed];
    });
  }

  /** An empty value removes the attribute. */
  withAttributesOf(update: HyperElement) {
    const attributes: Record<string, string> = Object.assign(Object.create(null), this.attributes);
    for (const [name, value] of Object.entries(update.attributes)) {
      if (name === "target") continue;
      if (value) attributes[name] = value;
      else delete attributes[name];
    }
    return this.with({ attributes });
  }

  private changeOne(change: (child: HyperElement) => readonly HyperElement[] | undefined) {
    for (const [index, child] of this.children.entries()) {
      const replacement = change(child);
      if (replacement) {
        return this.with({ children: [...this.children.slice(0, index), ...replacement, ...this.children.slice(index + 1)] });
      }
    }
  }
}

const openStyles = ["push", "sheet", "cover", "replace", "browser"] as const;
const closeScopes = ["screen", "sheet", "root"] as const;
export const swapStyles = ["outer", "inner", "append", "prepend", "before", "after", "delete", "none"] as const;
export type OpenStyle = (typeof openStyles)[number];
export type CloseScope = (typeof closeScopes)[number];
export type SwapStyle = (typeof swapStyles)[number];

const oneOf = <T extends string>(values: readonly T[], text: string | null | undefined) => values.find((value) => value === text);
export const parseOpen = (text: string) => oneOf(openStyles, text);
export const parseClose = (text: string | null) => oneOf(closeScopes, text);
export const parseSwap = (text: string | undefined) => oneOf(swapStyles, text);

export type Target = (element: HyperElement) => boolean;

/** Reads `#id`, or `this` for the element that carries it. */
export function parseTarget(text: string | undefined, on: HyperElement): Target | undefined {
  if (text === "this") return (element) => element.uid === on.uid;
  if (text?.startsWith("#")) {
    const id = text.slice(1);
    return (element) => element.id === id;
  }
}

/** The server broke the protocol. */
export class ProtocolError extends Error {}
