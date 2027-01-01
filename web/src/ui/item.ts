import { h, setAttribute, setText } from "./dom.ts";
import { holdsControl } from "./nested.ts";
import type { Component } from "./registry.ts";
import { checkmark } from "./selected.ts";
import { keyed, parts } from "./slot.ts";
import { warn } from "./warning.ts";

/** A row. It stays when it changes, and so do the controls in it. */
export const item: Component = (node) => {
  const leading = h("div", { class: "h-edge h-leading" });
  const title = h("div");
  const subtitle = h("div", { class: "h-muted" });
  const text = h("div", { class: "h-item-text" }, title, subtitle);
  const trailing = h("div", { class: "h-edge" });
  const element = h("div", { class: `h-item${node.isRow ? " h-pad" : ""}` }, leading, text, trailing);
  let icon: Element | undefined;
  let detail: Element | undefined;
  let mark: Element | undefined;

  const fillEdge = (edge: HTMLElement, tag: string) => {
    const inside = node.element.children.filter((child) => child.tag === tag).flatMap((child) => child.children);
    edge.hidden = !keyed(inside).length;
    node.fill(edge, inside, `${tag}/`);
  };
  const update = () => {
    element.classList.toggle("h-quiet", node.string("tone") === "secondary");
    element.classList.toggle("h-selected", node.isSelected);
    for (const { tag } of node.element.children) {
      if (parts.has(tag) || tag === "leading" || tag === "trailing") continue;
      warn(node.context, `<item> ignores <${tag}>. Put it in <leading> or <trailing>, or register the whole row as a component.`);
    }
    setText(title, node.string("title") ?? "");
    setText(subtitle, node.string("subtitle") ?? "");
    subtitle.hidden = !node.string("subtitle");
    fillEdge(leading, "leading");
    fillEdge(trailing, "trailing");

    icon?.remove();
    icon = node.icon("icon");
    if (icon) text.before(icon);
    detail?.remove();
    detail = undefined;
    if (node.isBusy) detail = h("div", { class: "h-spinner", role: "progressbar", "aria-label": node.words.loading });
    else if (node.string("detail")) detail = h("div", { class: "h-detail" }, node.string("detail"));
    if (detail) trailing.before(detail);
    mark?.remove();
    mark = node.isSelected ? checkmark(node) : undefined;
    if (mark) trailing.before(mark);

    // With something to do and a control inside, the row is a link or button of this name already.
    const isNamed = node.element.isTappable && holdsControl(node.element, node.context.registry);
    for (const part of [text, detail]) if (part && !node.isBusy) setAttribute(part, "aria-hidden", isNamed && "true");
  };
  update();
  return { element, update };
};
