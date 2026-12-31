import { h, setAttribute } from "./dom.ts";
import type { Component } from "./registry.ts";

/** Cards in a row that scrolls sideways. It can have the focus itself, so that the arrow keys reach cards without a control. */
export const carousel: Component = (node) => {
  const element = h("div", { class: `h-carousel${node.isRow ? " h-pad" : ""}`, role: "group", tabindex: 0 });
  const update = () => {
    const width = node.number("item-width");
    setAttribute(element, "aria-label", node.string("label"));
    element.style.gap = `${node.number("spacing") ?? 12}px`;
    if (!node.isRow) element.style.paddingInline = `${node.number("padding") ?? 0}px`;
    element.style.setProperty("--h-item", width === undefined ? null : `${width}px`);
    node.fill(element);
  };
  update();
  return { element, update };
};
