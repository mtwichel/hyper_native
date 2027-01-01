import { allows, contains, customValue, optionsOf, valuesOf } from "../core/options.ts";
import { choices, hasChoices, optionContent, optionNodes } from "./choices.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { errorText, newId, typingDelay } from "./inputs.ts";
import type { Component } from "./registry.ts";

/** Chips for what is chosen, and a list that opens under them. */
export const multiPicker: Component = (node) => {
  if (hasChoices(node)) return choices(node);
  const chosen = () => valuesOf(node.element, node.value);
  const isFull = () => chosen().length >= (node.number("max") ?? Infinity);
  const choose = (value: string, isOn: boolean) => {
    const others = chosen().filter((each) => each !== value);
    if (!allows(node.element, value, node.value)) return;
    node.enter((isOn ? [...others, value] : others).join("\n"), typingDelay);
    update();
  };

  const label = h("span", { class: "h-input-label", id: newId() });
  const chips = h("div", { class: "h-chips" });
  const field = h("input", {
    class: "h-input", autocomplete: "off", enterkeyhint: "done",
    oninput: () => update(),
    onkeydown: (event: KeyboardEvent) => {
      if (event.key !== "Enter" || event.isComposing) return;
      event.preventDefault();
      addTyped();
    },
  });
  const add = h("button", { type: "button", class: "h-button", onclick: () => addTyped() });
  const list = h("div", { class: "h-inline h-options" });
  const panel = h("div", { class: "h-panel", id: newId() }, field, add, list);
  const open = h("button", {
    type: "button", class: "h-button h-flush", "aria-controls": panel.id,
    onclick: () => {
      isOpen = !isOpen;
      update();
      if (isOpen && !field.hidden) field.focus();
    },
  });
  const group = h("div", { role: "group", "aria-labelledby": label.id }, label, chips, open, panel);
  const error = errorText(node, group);
  let isOpen = false;
  let [chipsShow, listShows] = ["", ""];

  function addTyped() {
    const value = customValue(node.element, field.value, chosen());
    if (value === undefined || isFull()) return;
    field.value = "";
    field.focus();
    choose(value, true);
  }

  const update = () => {
    const options = optionsOf(node.element);
    const nodes = optionNodes(node);
    const values = chosen();
    setText(label, node.string("label") ?? "");
    label.hidden = !node.string("label");

    const chipsNow = JSON.stringify([values, options, node.context.wordsKey]);
    if (chipsNow !== chipsShow) {
      const hadFocus = [...chips.children].indexOf(document.activeElement!);
      chipsShow = chipsNow;
      chips.replaceChildren(...values.map((value) => {
        const name = options.find((option) => option.value === value)?.label ?? value;
        const disabled = !allows(node.element, value, node.value);
        return h("button", { type: "button", class: "h-chip", disabled, "aria-label": node.words.remove(name), onclick: () => choose(value, false) },
          name, node.context.registry.iconNamed("close"));
      }));
      if (hadFocus >= 0) ((chips.children[hadFocus] ?? chips.lastElementChild ?? open) as HTMLElement).focus();
    }
    chips.hidden = !values.length;

    setText(open, isOpen ? node.words.done : (node.string("placeholder") ?? node.words.choose));
    setAttribute(open, "aria-expanded", String(isOpen));
    panel.hidden = !isOpen;
    field.hidden = !node.boolean("search") && !node.boolean("custom");
    const hint = node.boolean("search") ? node.words.search : node.words.add;
    setAttribute(field, "aria-label", hint);
    setAttribute(field, "placeholder", hint);
    const custom = customValue(node.element, field.value, values);
    add.hidden = custom === undefined;
    add.disabled = isFull();
    setText(add, custom === undefined ? "" : node.words.addValue(custom));

    const shown = node.boolean("search") ? options.filter((option) => contains(option, field.value)) : options;
    const listNow = JSON.stringify([shown, nodes.map(({ element }) => element.uid)]);
    if (listNow !== listShows) {
      listShows = listNow;
      list.replaceChildren(...shown.map((option) => {
        const { value } = option;
        const box: HTMLInputElement = h("input", { type: "checkbox", value, onchange: () => choose(value, box.checked) });
        return h("label", {}, box, ...optionContent(nodes[options.indexOf(option)]!));
      }));
    }
    for (const box of list.querySelectorAll("input")) {
      box.checked = values.includes(box.value);
      box.disabled = !allows(node.element, box.value, node.value);
    }
    error.update();
  };
  update();
  return { element: h("div", { class: "h-field h-pad" }, group, error.element), update };
};
