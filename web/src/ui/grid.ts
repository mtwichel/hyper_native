import { h } from "./dom.ts";
import type { Component } from "./registry.ts";

/** Cards in as many columns as fit. On the page it is like a list, also for what is beside it. */
export const grid: Component = (node) => {
  const element = h("div", { class: "h-list h-grid" });
  const update = () => {
    element.style.gap = `${node.number("spacing") ?? 12}px`;
    element.style.setProperty("--h-item", `${node.number("min-item-width") ?? 160}px`);
    node.fill(element);
  };
  update();
  return { element, update };
};
