import type { HyperElement } from "../core/element.ts";
import { avatar, avatarStack } from "./avatar.ts";
import { banner, card, chip, toneClass } from "./card.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { image } from "./image.ts";
import { registerInputs } from "./inputs.ts";
import { item } from "./item.ts";
import { menuButton } from "./menu.ts";
import type { Component, Node, Registry } from "./registry.ts";
import { drawn, keyed, type Keyed } from "./slot.ts";

const sides: Record<string, string> = { top: "start", leading: "start", center: "center", bottom: "end", trailing: "end" };
const oneOf = (value: string | undefined, values: string[], fallback: string) => (values.includes(value ?? "") ? value! : fallback);

/** A box around other elements. It stays when they change. */
const container = (tag: "div" | "form", className: string, style?: (node: Node, element: HTMLElement) => void): Component => (node) => {
  const element = h(tag, { class: className });
  const update = () => {
    style?.(node, element);
    node.fill(element);
  };
  update();
  return { element, update };
};

const stack = (className: string, align: string) =>
  container("div", className, (node, element) => {
    const { style } = element;
    style.gap = `${node.number("spacing") ?? 8}px`;
    style.alignItems = sides[node.string("align") ?? ""] ?? align;
    style.padding = className === "h-line" && node.isRow ? "10px 16px" : `${node.number("padding") ?? 0}px`;
    if (className === "h-line") element.classList.toggle("h-wrap", node.boolean("wrap"));
    // For lines of text. Only a column has a say in those.
    if (className === "h-column") style.setProperty("--h-align", style.alignItems);
  });

/** Rows in groups. Those outside a section form groups of their own. */
const list: Component = (node) => {
  const element = h("div", { class: "h-list" });
  const groups = new Map<string, { group: HTMLElement; header: HTMLElement; rows: HTMLElement; footer: HTMLElement }>();
  const update = () => {
    const wanted: { key: string; rows: Keyed[]; section?: HyperElement }[] = [];
    for (const [key, child] of keyed(node.element.children)) {
      if (child.tag === "section") {
        const rows = keyed(child.children);
        // One with nothing to show takes no space.
        if (rows.length || child.get("header") || child.get("footer")) wanted.push({ key, rows, section: child });
      } else if (wanted.length && !wanted.at(-1)!.section) wanted.at(-1)!.rows.push([key, child]);
      else wanted.push({ key: `loose/${wanted.length}`, rows: [[key, child]] });
    }
    for (const [key, { group }] of groups) {
      if (wanted.some((each) => each.key === key)) continue;
      group.remove();
      groups.delete(key);
    }
    for (const [index, { key, rows, section }] of wanted.entries()) {
      let parts = groups.get(key);
      if (!parts) {
        const header = h("h2", { class: "h-group-header" });
        const footer = h("p", { class: "h-group-footer" });
        const body = h("ul", { class: "h-rows", role: "list" });
        parts = { group: h("section", { class: "h-group" }, header, body, footer), header, rows: body, footer };
        groups.set(key, parts);
      }
      for (const [part, text] of [[parts.header, section?.get("header")], [parts.footer, section?.get("footer")]] as const) {
        setText(part, text ?? "");
        part.hidden = !text;
      }
      node.fillKeyedRows(parts.rows, rows, `${key}/`);
      if (element.children[index] !== parts.group) element.insertBefore(parts.group, element.children[index] ?? null);
    }
  };
  update();
  return { element, update };
};

const section: Component = (node) => {
  const header = h("h2", { class: "h-group-header" });
  const body = h("div", { class: "h-column" });
  const footer = h("p", { class: "h-group-footer" });
  const update = () => {
    for (const [part, name] of [[header, "header"], [footer, "footer"]] as const) {
      setText(part, node.string(name) ?? "");
      part.hidden = !node.string(name);
    }
    node.fill(body);
  };
  update();
  return { element: h("section", { class: "h-section" }, header, body, footer), update };
};

const text: Component = (node) => {
  const style = oneOf(node.string("style"), ["title", "headline", "subheadline", "caption", "quote"], "body");
  const weight = oneOf(node.string("weight"), ["regular", "semibold", "bold"], "");
  const tag = style === "title" ? "h2" : style === "headline" ? "h3" : style === "quote" ? "blockquote" : "p";
  const element = h(tag, {
    class: `h-text h-text-${style}${weight && ` h-weight-${weight}`}${toneClass(node)}${node.isRow ? " h-pad" : ""}`,
  });
  const lines = node.number("max-lines") ?? 0;
  // Inside, or the first line too many would show in the padding.
  const words = lines >= 1 ? h("span", { class: "h-lines" }) : element;
  if (words !== element) {
    words.style.setProperty("--h-lines", String(Math.floor(lines)));
    element.append(words);
  }
  if (node.element.children.length) node.fillInline(words);
  else words.textContent = node.text;
  return element;
};

const spinner = () => h("div", { class: "h-spinner", role: "progressbar", "aria-label": "Loading" });

const progress: Component = (node) => {
  const value = node.number("value");
  if (value === undefined) return spinner();
  const percent = Math.round(Math.min(1, Math.max(0, value)) * 100);
  const bar = h("div", { class: "h-progress-value" });
  bar.style.width = `${percent}%`;
  return h("div", {
    class: "h-progress", role: "progressbar", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": percent,
    "aria-label": node.string("label") ?? "Progress",
  }, bar);
};

const empty: Component = (node) => {
  const icon = h("span", { class: "h-empty-icon" });
  const picture = h("div", { class: "h-empty-part" });
  const title = h("h2");
  const message = h("p", { class: "h-muted" });
  const actions = h("div", { class: "h-empty-part h-empty-actions" });
  const update = () => {
    // Whatever comes before the first button takes the icon's place, and the rest goes below the words.
    const { children } = node.element;
    const first = children.findIndex((child) => drawn([child])[0]?.tag === "button");
    const start = first < 0 ? children.length : first;
    const hasPicture = drawn(children.slice(0, start)).length > 0;
    const symbol = !hasPicture && node.icon("icon");
    icon.replaceChildren(...(symbol ? [symbol] : []));
    icon.hidden = !symbol;
    picture.hidden = !hasPicture;
    actions.hidden = start === children.length;
    setText(title, node.string("title") ?? "");
    setText(message, node.string("message") ?? "");
    message.hidden = !node.string("message");
    node.fill(picture, children.slice(0, start), "picture/");
    node.fill(actions, children.slice(start), "actions/");
  };
  update();
  return { element: h("div", { class: "h-empty" }, icon, picture, title, message, actions), update };
};

const button: Component = (node) => {
  const element = h("button", { type: "button", onclick: () => node.perform() });
  const update = () => {
    const style = oneOf(node.string("style"), ["primary", "secondary", "outlined"], "plain");
    const icon = node.icon("icon");
    const label = node.string("label") ?? "";
    const badge = node.string("badge");
    element.className = `h-button h-${style}${node.string("role") === "destructive" ? " h-destructive" : ""}${node.isRow ? " h-row-button" : ""}${icon ? " h-has-icon" : ""}`;
    element.disabled = node.boolean("disabled");
    setAttribute(element, "aria-busy", node.isBusy && "true");
    setAttribute(element, "title", icon && label);
    element.replaceChildren(
      ...(icon ? [icon] : []),
      h("span", { class: "h-label" }, label),
      ...(badge ? [h("span", { class: "h-count" }, badge)] : []),
    );
  };
  update();
  return { element, update };
};

const menu: Component = (node) => {
  const icon = node.icon("icon") ?? node.context.registry.iconNamed("more")!;
  return h("div", { class: "h-menu-anchor" },
    menuButton(node.string("label") ?? "More", icon, () => drawn(node.element.children).map((child) => node.at(child))));
};

export function registerCore(registry: Registry) {
  registry
    // Layout
    .component("column", stack("h-column", "start"))
    .component("row", stack("h-line", "center"))
    .component("list", list)
    .component("section", section)
    // Whatever draws elements puts what is in a slot in its place.
    .component("slot", container("div", "h-column"))
    .component("card", card)
    .component("spacer", () => h("div", { class: "h-spacer" }))
    .component("divider", () => h("hr", { class: "h-divider" }))
    // Content
    .component("text", text)
    .component("icon", (node) => {
      const size = oneOf(node.string("size"), ["small", "large"], "medium");
      return h("span", { class: `h-icon-${size}${toneClass(node)}` }, node.icon("name"));
    })
    .component("image", image)
    .component("avatar", avatar)
    .component("avatar-stack", avatarStack)
    .component("item", item)
    .component("badge", (node) => h("span", { class: `h-badge${toneClass(node)}` }, node.text))
    .component("chip", chip)
    .component("banner", banner)
    .component("progress", progress)
    .component("empty", empty)
    // Actions
    .component("button", button, { handlesTaps: true })
    .component("menu", menu, { handlesTaps: true })
    // Input
    .component("form", (node) => {
      const drawn = container("form", "h-form")(node);
      const element = "element" in drawn ? drawn.element : drawn;
      element.setAttribute("novalidate", "");
      // Buttons do this, with the address the server gave.
      element.addEventListener("submit", (event) => event.preventDefault());
      return drawn;
    });
  registerInputs(registry);
}
