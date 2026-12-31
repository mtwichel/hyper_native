import type { HyperElement } from "../core/element.ts";
import { allows, toggled, valuesOf } from "../core/options.ts";
import { h, setText } from "./dom.ts";
import { errorText, newId, typingDelay } from "./inputs.ts";
import type { Component, Node } from "./registry.ts";

export const optionNodes = (node: Node) => node.element.children.filter((child) => child.tag === "option").map((child) => node.at(child));

/** What an option shows: its picture or icon, its label, and its detail under that. */
export function optionContent(option: Node): Element[] {
  const image = option.url("image");
  const picture = image ? h("img", { class: "h-pick-image", src: image.href, alt: "" }) : option.icon("icon");
  const label = option.string("label") ?? option.string("value") ?? "";
  const detail = option.string("detail");
  const text = detail ? h("span", { class: "h-pick-text" }, h("span", {}, label), " ", h("span", { class: "h-muted" }, detail)) : h("span", {}, label);
  return picture ? [picture, text] : [text];
}

export const hasChoices = (node: Node) => ["chips", "cards"].includes(node.string("style") ?? "");

/** All options of a picker as chips or cards. They are radio buttons or checkboxes, for the keyboard and screen readers. */
export const choices: Component = (node) => {
  const isMultiple = node.element.tag === "multi-picker";
  const name = newId();
  const label = h("p", { class: "h-input-label", id: newId() });
  const group = h("div", { class: `h-picks h-picks-${node.string("style")}`, role: isMultiple ? "group" : "radiogroup", "aria-labelledby": label.id });
  const error = errorText(node, group);
  let drawnFor: HyperElement | undefined;
  let inputs: HTMLInputElement[] = [];

  const draw = () => {
    const focused = inputs.find((input) => input === document.activeElement)?.value;
    inputs = optionNodes(node).map((option) => {
      const value = option.string("value") ?? "";
      return h("input", { type: isMultiple ? "checkbox" : "radio", name, value, onchange: () => {
        const next = toggled(node.element, value, node.value);
        if (next !== undefined) node.enter(next, isMultiple ? typingDelay : 0);
        update();
      } });
    });
    group.replaceChildren(...optionNodes(node).map((option, index) => h("label", { class: "h-pick" },
      inputs[index], ...optionContent(option), h("span", { class: "h-mark" }, node.iconNamed("check")))));
    if (focused !== undefined) inputs.find((input) => input.value === focused)?.focus();
  };
  const update = () => {
    if (drawnFor !== node.element) draw();
    drawnFor = node.element;
    setText(label, node.string("label") ?? "");
    label.hidden = !node.string("label");
    const chosen = valuesOf(node.element, node.value);
    for (const input of inputs) {
      input.checked = chosen.includes(input.value);
      input.disabled = node.isDisabled || !allows(node.element, input.value, node.value);
    }
    error.update();
  };
  update();
  return { element: h("div", { class: "h-field h-pad" }, label, group, error.element), update };
};
