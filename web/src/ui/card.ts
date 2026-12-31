import { h } from "./dom.ts";
import type { Component, Node } from "./registry.ts";
import { checkmark } from "./selected.ts";
import { drawn } from "./slot.ts";

const tones = /^(accent|secondary|success|warning|danger)$/;
export const toneClass = (node: Node) => {
  const tone = node.string("tone");
  return tone && tones.test(tone) ? ` h-tone-${tone}` : "";
};

export const card: Component = (node) => {
  const element = h("div", { class: "h-column h-card" });
  let mark: HTMLElement | undefined;
  const update = () => {
    element.style.gap = `${node.number("spacing") ?? 8}px`;
    element.style.padding = `${node.number("padding") ?? 16}px`;
    mark?.remove();
    node.fill(element);
    element.classList.toggle("h-selected", node.isSelected);
    mark = node.isSelected ? checkmark(node) : undefined;
    if (mark) element.append(mark);
  };
  update();
  return { element, update };
};

export const chip: Component = (node) =>
  h("span", { class: `h-chip${toneClass(node)}${node.isSelected ? " h-selected" : ""}` },
    node.isSelected ? checkmark(node) : node.icon("icon"), h("span", {}, node.text));

export const banner: Component = (node) => {
  const icon = h("span", { class: "h-banner-icon" });
  const title = h("p", { class: "h-banner-title" });
  const message = h("p");
  const actions = h("div", { class: "h-line h-wrap" });
  const element = h("div", {}, icon, h("div", { class: "h-banner-text" }, title, message, actions));
  const update = () => {
    element.className = `h-banner${toneClass(node)}`;
    const symbol = node.icon("icon");
    icon.replaceChildren(...(symbol ? [symbol] : []));
    icon.hidden = !symbol;
    for (const [part, name] of [[title, "title"], [message, "message"]] as const) {
      part.textContent = node.string(name) ?? "";
      part.hidden = !node.string(name);
    }
    actions.hidden = drawn(node.element.children).length === 0;
    node.fill(actions);
  };
  update();
  return { element, update };
};
