import { h } from "./dom.ts";
import type { Node } from "./registry.ts";

/** Shows that something is chosen without a color. Read aloud only where no control says so already. */
export const checkmark = (node: Node) => {
  const isSilent = node.element.isTappable;
  return h("span", { class: "h-mark", role: !isSilent && "img", "aria-label": !isSilent && node.words.selected }, node.iconNamed("check"));
};
