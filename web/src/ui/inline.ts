import { HyperElement } from "../core/element.ts";
import { h } from "./dom.ts";
import type { Component } from "./registry.ts";

/** What can be inside a `text`. Anything else there shows only its words. */
export function inlineComponent(tag: string): { draw: Component; handlesTaps: boolean } {
  return { draw: parts[tag] ?? part("span"), handlesTaps: tag !== "link" };
}

const part = (tag: "b" | "i" | "s" | "code" | "span", className?: string): Component => (node) => {
  const element = h(tag, { class: className });
  const update = () => {
    if (node.element.children.length) node.fillInline(element);
    else if (element.textContent !== node.text) element.textContent = node.text;
  };
  update();
  return { element, update };
};

const parts: Record<string, Component> = {
  [HyperElement.words]: part("span"), b: part("b"), i: part("i"), s: part("s"), code: part("code"), link: part("span", "h-link"),
};
