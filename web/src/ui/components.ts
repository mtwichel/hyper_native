import type { HyperElement } from "../core/element.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { registerInputs } from "./inputs.ts";
import { menuButton } from "./menu.ts";
import type { Component, Node, Registry } from "./registry.ts";

const sides: Record<string, string> = { top: "start", leading: "start", center: "center", bottom: "end", trailing: "end" };
const toneClass = (node: Node) => {
  const tone = node.string("tone");
  return tone && /^(accent|secondary|success|warning|danger)$/.test(tone) ? ` h-tone-${tone}` : "";
};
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
  container("div", className, (node, { style }) => {
    style.gap = `${node.number("spacing") ?? 8}px`;
    style.alignItems = sides[node.string("align") ?? ""] ?? align;
    style.padding = `${node.number("padding") ?? 0}px`;
    // For lines of text. Only a column has a say in those.
    if (className === "h-column") style.setProperty("--h-align", style.alignItems);
  });

/** Rows in groups. Those outside a section form groups of their own. */
const list: Component = (node) => {
  const element = h("div", { class: "h-list" });
  const groups = new Map<string, { group: HTMLElement; header: HTMLElement; rows: HTMLElement; footer: HTMLElement }>();
  const update = () => {
    const wanted: { key: string; rows: readonly HyperElement[]; section?: HyperElement }[] = [];
    let isLoose = false;
    for (const [index, child] of node.element.children.entries()) {
      if (child.tag === "section") {
        const key = child.id && !wanted.some(({ key }) => key === `#${child.id}`) ? `#${child.id}` : `section/${index}`;
        wanted.push({ key, rows: child.children, section: child });
      } else if (isLoose) wanted.at(-1)!.rows = [...wanted.at(-1)!.rows, child];
      else wanted.push({ key: `loose/${wanted.length}`, rows: [child] });
      isLoose = child.tag !== "section";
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
      node.fillRows(parts.rows, rows, `${key}/`);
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
  const style = oneOf(node.string("style"), ["title", "headline", "subheadline", "caption"], "body");
  const weight = oneOf(node.string("weight"), ["regular", "semibold", "bold"], "");
  const tag = style === "title" ? "h2" : style === "headline" ? "h3" : "p";
  const element = h(tag, {
    class: `h-text h-text-${style}${weight && ` h-weight-${weight}`}${toneClass(node)}${node.isRow ? " h-pad" : ""}`,
  });
  if (node.element.children.length) node.fillInline(element);
  else element.textContent = node.text;
  return element;
};

const image: Component = (node) => {
  const picture = h("img", { loading: "lazy", decoding: "async" });
  const element = h("div", { class: "h-image" }, picture);
  // Without a picture, the box is a placeholder.
  picture.onload = () => (picture.hidden = false);
  picture.onerror = () => (picture.hidden = true);
  const update = () => {
    const ratio = node.number("ratio") ?? 1;
    element.style.aspectRatio = String(ratio > 0 ? ratio : 1);
    picture.alt = node.string("label") ?? "";
    const source = node.url("src")?.href;
    if (picture.getAttribute("src") !== (source ?? null)) setAttribute(picture, "src", source);
    if (!source) picture.hidden = true;
  };
  update();
  return { element, update };
};

const spinner = () => h("div", { class: "h-spinner", role: "progressbar", "aria-label": "Loading" });

const item: Component = (node) => h("div", { class: "h-item h-pad" },
  node.icon("icon"),
  h("div", { class: "h-item-text" },
    h("div", {}, node.string("title") ?? ""),
    node.string("subtitle") && h("div", { class: "h-muted" }, node.string("subtitle"))),
  node.isBusy ? spinner() : node.string("detail") && h("div", { class: "h-detail" }, node.string("detail")));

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

const empty: Component = (node) => h("div", { class: "h-empty" },
  node.icon("icon"),
  h("h2", {}, node.string("title") ?? ""),
  node.string("message") && h("p", { class: "h-muted" }, node.string("message")));

const button: Component = (node) => {
  const element = h("button", { type: "button", onclick: () => node.perform() });
  const update = () => {
    const style = oneOf(node.string("style"), ["primary", "secondary"], "plain");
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
    menuButton(node.string("label") ?? "More", icon, () => node.element.children.map((child) => node.at(child))));
};

export function registerCore(registry: Registry) {
  registry
    // Layout
    .component("column", stack("h-column", "start"))
    .component("row", stack("h-line", "center"))
    .component("list", list)
    .component("section", section)
    .component("spacer", () => h("div", { class: "h-spacer" }))
    .component("divider", () => h("hr", { class: "h-divider" }))
    // Content
    .component("text", text)
    .component("icon", (node) => {
      const size = oneOf(node.string("size"), ["small", "large"], "medium");
      return h("span", { class: `h-icon-${size}${toneClass(node)}` }, node.icon("name"));
    })
    .component("image", image)
    .component("item", item)
    .component("badge", (node) => h("span", { class: `h-badge${toneClass(node)}` }, node.text))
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
