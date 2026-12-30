import { h, setAttribute, setText } from "./dom.ts";
import { errorText } from "./inputs.ts";
import type { Component } from "./registry.ts";

const types: Record<string, string> = { time: "time", datetime: "datetime-local" };

/** The browser's own picker, which shows dates as the user's browser does. */
export const dateField: Component = (node) => {
  /** What the input held after it was last set, in the browser's own form. */
  let drawn = "";
  let shown: string | undefined;
  const show = (value: string) => {
    shown = value;
    input.value = value;
    drawn = input.value;
  };
  const clamp = (value: string) => {
    const [min, max] = [node.string("min"), node.string("max")];
    return min && value < min ? min : max && value > max ? max : value;
  };
  /** Not while it is half empty, or while the first digits of a year are typed. */
  const isWhole = () =>
    input.value ? input.type === "time" || !input.value.startsWith("0") : node.boolean("clearable") && !input.validity.badInput;
  const enter = (value: string, delay = 0) => {
    shown = drawn = value;
    node.enter(value, delay);
  };
  const input = h("input", {
    class: "h-input h-date",
    oninput: () => {
      if (isWhole() && (!input.value || clamp(input.value) === input.value)) enter(input.value, 500);
    },
    // The keyboard can enter what the picker would not offer.
    onblur: () => {
      if (input.value === drawn && !input.validity.badInput) return;
      const value = isWhole() && input.value ? clamp(input.value) : node.value;
      show(value);
      node.enter(value);
    },
  });
  const label = h("span", { class: "h-grow" });
  const error = errorText(node, input);
  const update = () => {
    setAttribute(input, "type", types[node.string("kind") ?? ""] ?? "date");
    for (const name of ["name", "min", "max"]) setAttribute(input, name, node.string(name));
    // Takes away the browser's button that clears it.
    setAttribute(input, "required", !node.boolean("clearable"));
    setText(label, node.string("label") ?? "");
    // Setting it would lose what is half typed.
    if (node.value !== shown) show(node.value);
    error.update();
  };
  update();
  return { element: h("div", { class: "h-field h-pad" }, h("label", { class: "h-setting" }, label, input), error.element), update };
};
