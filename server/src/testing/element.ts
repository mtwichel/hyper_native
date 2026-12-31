/** What to look for: `#id`, a label, or attributes, such as `{ tag: "item", title: "Tea" }`. */
export type Query = string | { tag?: string; label?: string; [attribute: string]: string | undefined };

type Node = TestElement | string;
export type Swap = "outer" | "inner" | "append" | "prepend" | "before" | "after" | "delete" | "none";
type Target = (element: TestElement) => boolean;

let lastUid = 0;

/** One element on a screen. It never changes: an answer from the server makes a new one. */
export class TestElement {
  readonly tag: string;
  readonly attributes: Readonly<Record<string, string>>;
  readonly content: readonly Node[];
  /** Stays when only the attributes or the children change. */
  readonly uid: number;

  constructor(tag: string, attributes: Readonly<Record<string, string>>, content: readonly Node[], uid = ++lastUid) {
    this.tag = tag;
    this.attributes = attributes;
    this.content = content;
    this.uid = uid;
  }

  get(name: string): string | undefined {
    return Object.hasOwn(this.attributes, name) ? this.attributes[name] : undefined;
  }
  get id() {
    return this.get("id");
  }
  get children() {
    return this.content.filter((node) => typeof node !== "string");
  }
  /** All the words in it, without those in attributes. */
  get text(): string {
    return this.words.trim();
  }
  private get words(): string {
    return this.content.map((node) => (typeof node === "string" ? node : node.words)).join("");
  }

  /** The one element in here that fits. Throws if there is none, or more than one. */
  find(query: Query): TestElement {
    const found = this.findAll(query);
    if (found.length === 1) return found[0];
    throw new Error(found.length
      ? `${found.length} elements in ${this.name} fit ${show(query)}: ${found.map((each) => each.name).join(", ")}. Say more, or look inside one of them.`
      : `Nothing in ${this.name} fits ${show(query)}. It has ${this.all.map((each) => each.name).join(", ") || "nothing"}.`);
  }

  findAll(query: Query): TestElement[] {
    return this.all.filter((element) => element.fits(query));
  }

  has(query: Query) {
    return this.findAll(query).length > 0;
  }

  /** Everything in here, except what only an app without a component would show. */
  private get all(): TestElement[] {
    return this.children.flatMap((child) => (child.tag === "fallback" ? [] : [child, ...child.all]));
  }

  private fits(query: Query): boolean {
    if (typeof query === "string") return query.startsWith("#") ? this.id === query.slice(1) : this.labels.includes(query);
    return Object.entries(query).every(([name, value]) =>
      value === undefined || (name === "tag" ? this.tag === value : name === "label" ? this.labels.includes(value) : this.get(name) === value));
  }

  /** What a person could call it. */
  private get labels() {
    // Bold words are a part of the text around them.
    if (["b", "i", "s", "code"].includes(this.tag)) return [];
    const own = this.tag === "text" ? this.text : this.content.filter((node) => typeof node === "string").join("").trim();
    return [...["label", "title", "name", "placeholder"].map((name) => this.get(name)), own].filter(Boolean);
  }

  /** For errors, such as `<button "Add">`. */
  get name() {
    const label = this.id ? `#${this.id}` : this.labels[0] && JSON.stringify(this.labels[0]);
    return `<${this.tag}${label ? ` ${label}` : ""}>`;
  }

  /** Its markup. */
  toString(): string {
    const attributes = Object.entries(this.attributes).map(([name, value]) => ` ${name}="${escape(value)}"`).join("");
    const content = this.content.map((node) => (typeof node === "string" ? escape(node) : node.toString())).join("");
    return content ? `<${this.tag}${attributes}>${content}</${this.tag}>` : `<${this.tag}${attributes}/>`;
  }

  // The rules for swaps, as in every client

  first(matches: Target): TestElement | undefined {
    if (matches(this)) return this;
    for (const child of this.children) {
      const found = child.first(matches);
      if (found) return found;
    }
  }

  with({ attributes = this.attributes, content = this.content }: { attributes?: Record<string, string>; content?: readonly Node[] }) {
    return new TestElement(this.tag, attributes, content, this.uid);
  }

  /** Undefined if the target isn't here. The root can be filled, but not replaced or removed. */
  swap(target: Target, style: Swap, content: readonly Node[]): TestElement | undefined {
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

  private fill(style: Swap, content: readonly Node[]) {
    switch (style) {
      case "inner": return this.with({ content });
      case "append": return this.with({ content: [...this.content, ...content] });
      case "prepend": return this.with({ content: [...content, ...this.content] });
      case "none": return this;
    }
  }

  /** Applies an `<update>`. Undefined if its target isn't here. */
  apply(update: TestElement): TestElement | undefined {
    const target = targetOf(update.get("target"), update);
    if (!target) return;
    const style = swapOf(update);
    if (update.children.length || style) return this.swap(target, style ?? "outer", update.children);
    return this.setAttributes(target, update);
  }

  private setAttributes(target: Target, update: TestElement): TestElement | undefined {
    if (target(this)) return this.withAttributesOf(update);
    return this.changeOne((child) => {
      const changed = child.setAttributes(target, update);
      return changed && [changed];
    });
  }

  /** An empty value removes the attribute. */
  withAttributesOf(update: TestElement) {
    const { target: _, ...changes } = update.attributes;
    return this.with({ attributes: Object.fromEntries(Object.entries({ ...this.attributes, ...changes }).filter(([name, value]) => value || !(name in changes))) });
  }

  private changeOne(change: (child: TestElement) => readonly Node[] | undefined) {
    for (const [index, child] of this.content.entries()) {
      const replacement = typeof child === "string" ? undefined : change(child);
      if (replacement) return this.with({ content: [...this.content.slice(0, index), ...replacement, ...this.content.slice(index + 1)] });
    }
  }
}

const swaps = ["outer", "inner", "append", "prepend", "before", "after", "delete", "none"] as const;
export const swapOf = (element: TestElement): Swap | undefined => swaps.find((each) => each === element.get("swap"));

/** Reads `#id`, or `this` for the element that carries it. */
export function targetOf(text: string | undefined, on: TestElement): Target | undefined {
  if (text === "this") return ({ uid }) => uid === on.uid;
  if (text?.startsWith("#")) return ({ id }) => id === text.slice(1);
}

const show = (query: Query) => JSON.stringify(query);
const escape = (text: string) =>
  text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/\n/g, "&#10;");

/** Reads markup. Throws if it is not one XML element, since no client would show it. */
export function parse(xml: string): TestElement {
  const token = /<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<!\[CDATA\[([\s\S]*?)\]\]>|<\/([^\s<>/]+)\s*>|<([^\s<>/!?"'=]+)((?:\s+[^\s<>/"'=]+\s*=\s*(?:"[^"<]*"|'[^'<]*'))*)\s*(\/?)>|([^<]+)/y;
  const root: Node[] = [];
  const open: { tag: string; attributes: Record<string, string>; content: Node[] }[] = [];
  const fail = (reason: string, at: number): never => {
    throw new Error(`The markup is not XML: ${reason}, at ${JSON.stringify(xml.slice(Math.max(0, at - 20), at + 40))}`);
  };
  while (token.lastIndex < xml.length) {
    const at = token.lastIndex;
    const match = token.exec(xml) ?? fail("a tag is damaged", at);
    const [, data, end, tag, attributes, isEmpty, words] = match;
    const content = open.at(-1)?.content ?? root;
    if (data !== undefined) content.push(data);
    else if (words !== undefined) content.push(decode(words, () => fail("an & stands alone", at)));
    else if (tag !== undefined) {
      const read: Record<string, string> = {};
      for (const [, name, quoted] of attributes.matchAll(/([^\s=]+)\s*=\s*("[^"]*"|'[^']*')/g)) {
        if (Object.hasOwn(read, name)) fail(`two attributes ${name}`, at);
        read[name] = decode(quoted.slice(1, -1).replace(/[\t\r\n]/g, " "), () => fail("an & stands alone", at));
      }
      if (isEmpty) content.push(new TestElement(tag, read, []));
      else open.push({ tag, attributes: read, content: [] });
    } else if (end !== undefined) {
      const last = open.pop();
      if (last?.tag !== end) fail(`</${end}> closes ${last ? `<${last.tag}>` : "nothing"}`, at);
      (open.at(-1)?.content ?? root).push(new TestElement(last!.tag, last!.attributes, last!.content));
    }
  }
  if (open.length) fail(`<${open.at(-1)!.tag}> is not closed`, xml.length);
  const [element, ...rest] = root.filter((node) => typeof node !== "string" || node.trim());
  if (!(element instanceof TestElement) || rest.length) return fail("it has to be one element", 0);
  return element;
}

const named: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" };
const decode = (text: string, fail: () => never) =>
  text.replace(/&(?:#x([\da-f]+);|#(\d+);|(amp|lt|gt|quot|apos);|)/gi, (_, hex, decimal, name) =>
    hex ? String.fromCodePoint(parseInt(hex, 16)) : decimal ? String.fromCodePoint(Number(decimal)) : (named[name] ?? fail()));
