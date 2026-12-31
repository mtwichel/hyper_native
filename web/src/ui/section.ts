import type { HyperElement } from "../core/element.ts";
import { isCollapsible } from "../core/open-sections.ts";
import { h, setAttribute, setText, svgIcon } from "./dom.ts";
import type { Component, Node } from "./registry.ts";

/** The header of a section, with a button if that opens and closes it. */
export class SectionHeader {
  readonly element = h("h2", { class: "h-group-header" });
  private section?: HyperElement;
  private words = h("span");
  private button = h(
    "button", { type: "button", class: "h-collapse", "data-control": "true", onclick: () => this.toggle() },
    this.words, svgIcon("M10,6L8.59,7.41 13.17,12l-4.58,4.59L10,18l6,-6z"),
  );

  constructor(private node: Node, private changed: () => void) {}

  /** Shows the header of `section`, and tells whether that is open. */
  update(section: HyperElement | undefined): boolean {
    this.section = section;
    const text = section?.get("header") ?? "";
    this.element.hidden = !text;
    if (!section || !isCollapsible(section)) {
      setText(this.element, text);
      return true;
    }
    const isOpen = this.node.screen.sections.isOpen(section);
    setText(this.words, text);
    setAttribute(this.button, "aria-expanded", String(isOpen));
    if (this.button.parentElement !== this.element) this.element.replaceChildren(this.button);
    return isOpen;
  }

  private toggle() {
    this.node.screen.sections.toggle(this.section!);
    this.changed();
  }
}

/** A section outside a list. */
export const section: Component = (node) => {
  const body = h("div", { class: "h-column" });
  const footer = h("p", { class: "h-group-footer" });
  const update = () => {
    const isOpen = header.update(node.element);
    const below = isOpen && node.string("footer");
    setText(footer, below || "");
    footer.hidden = !below;
    body.hidden = !isOpen;
    node.fill(body, isOpen ? node.element.children : []);
  };
  const header = new SectionHeader(node, update);
  update();
  return { element: h("section", { class: "h-section" }, header.element, body, footer), update };
};
