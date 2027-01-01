import { dateField } from "./date-field.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { choices, hasChoices, optionContent, optionNodes } from "./choices.ts";
import { multiPicker } from "./multi-picker.ts";
import { fileField } from "./file-field.ts";
import { formatPhone, sentPhone, shownPhone } from "../core/phone.ts";
import type { Component, Node, Registry } from "./registry.ts";
import { suggestionList } from "./suggestions.ts";
import { focusFirst, setHints } from "./text-hints.ts";

/** How long to wait for the next key before asking the server. */
export const typingDelay = 300;
let lastId = 0;
export const newId = () => `h-${++lastId}`;

function setValue(field: HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement, value: string) {
  // Even the same value would move the cursor.
  if (field.value !== value) field.value = value;
}

/** What is wrong with an input, read aloud with it. */
export function errorText(node: Node, field: HTMLElement) {
  const element = h("p", { class: "h-error", id: newId() });
  const update = () => {
    const error = node.string("error");
    setText(element, error ?? "");
    element.hidden = !error;
    setAttribute(field, "aria-invalid", error && "true");
    setAttribute(field, "aria-describedby", error && element.id);
  };
  return { element, update };
}

/** For browsers in which a field can't grow with its text by itself. */
function grow(area: HTMLTextAreaElement) {
  if (globalThis.CSS?.supports?.("field-sizing", "content")) return;
  area.style.height = "auto";
  if (area.scrollHeight) area.style.height = `${area.scrollHeight + area.offsetHeight - area.clientHeight}px`;
}

/** Formats what is in the field, with the cursor at the same digit. */
function formatTyped(input: HTMLInputElement, node: Node, change?: string) {
  const { text, cursor } = formatPhone(
    input.value, input.selectionStart ?? input.value.length, node.string("country"), change === "deleteContentForward");
  if (input.value === text && input.selectionStart === cursor) return;
  setValue(input, text);
  input.setSelectionRange(cursor, cursor);
}

const textInput = (isArea: boolean): Component => (node) => {
  const isPhone = () => !isArea && node.string("kind") === "phone";
  const input: HTMLInputElement | HTMLTextAreaElement = h(isArea ? "textarea" : "input", {
    class: `h-input${isArea ? " h-area" : ""}`,
    oninput: (event: Event) => {
      if (isPhone() && !(event as InputEvent).isComposing) formatTyped(input as HTMLInputElement, node, (event as InputEvent).inputType);
      suggestions?.open();
      node.enter(isPhone() ? sentPhone(input.value, node.string("country")) : input.value, typingDelay);
      suggestions?.update();
      if (isArea) grow(input as HTMLTextAreaElement);
    },
    oncompositionend: () => {
      if (isPhone()) formatTyped(input as HTMLInputElement, node);
    },
    onkeydown: (event: KeyboardEvent) => {
      if (suggestions?.handleKey(event) || isArea || event.key !== "Enter" || event.isComposing) return;
      event.preventDefault();
      node.context.app.submitFrom(node.element, node.screen);
    },
  });
  const label = h("span", { class: "h-input-label" });
  const suggestions = isArea ? undefined : suggestionList(node, input);
  const error = errorText(node, input);
  const update = () => {
    const kind = isArea ? undefined : node.string("kind");
    const [name, placeholder] = [node.string("label"), node.string("placeholder")];
    setHints(input, node, kind);
    setAttribute(input, "name", node.string("name"));
    setAttribute(input, "placeholder", placeholder);
    setAttribute(input, "aria-label", name === undefined ? placeholder : undefined);
    setText(label, name ?? "");
    label.hidden = !name;
    // What was typed stays as it is while it means the same number.
    if (isPhone()) {
      const country = node.string("country");
      if (sentPhone(input.value, country) !== node.value) setValue(input, shownPhone(node.value, country));
    // An area holds every line break as \n.
    } else setValue(input, isArea ? node.value.replace(/\r\n?/g, "\n") : node.value);
    if (isArea) {
      const least = Math.max(1, node.number("min-lines") ?? 3);
      setAttribute(input, "rows", least);
      input.style.setProperty("--h-least", String(least));
      input.style.setProperty("--h-most", String(Math.max(least, node.number("max-lines") ?? 8)));
      // It has no height until it is on the page.
      requestAnimationFrame(() => grow(input as HTMLTextAreaElement));
    }
    suggestions?.update();
    error.update();
  };
  update();
  if (node.boolean("autofocus")) focusFirst(input);
  return { element: h("div", { class: "h-field h-pad" }, h("label", {}, label, input), ...(suggestions?.elements ?? []), error.element), update };
};

const toggle: Component = (node) => {
  const input = h("input", {
    type: "checkbox", role: "switch", class: "h-switch",
    onchange: () => (node.value = String(input.checked)),
  });
  const label = h("span", { class: "h-grow" });
  const error = errorText(node, input);
  const update = () => {
    input.checked = node.value === "true";
    setText(label, node.string("label") ?? "");
    error.update();
  };
  update();
  return { element: h("div", { class: "h-field h-pad" }, h("label", { class: "h-setting" }, label, input), error.element), update };
};

const picker: Component = (node) => {
  if (hasChoices(node)) return choices(node);
  const element = h("div", { class: "h-field h-pad" });
  const group = newId();
  let drawnFor: unknown;
  let show = () => {};
  const draw = () => {
    const options = node.element.children.filter((child) => child.tag === "option")
      .map((option) => ({ value: option.get("value") ?? "", label: option.get("label") ?? "", detail: option.get("detail"), disabled: option.isDisabled }));
    const label = node.string("label") ?? "";
    const style = node.string("style");
    if (style !== "segmented" && style !== "inline") {
      const select = h("select", { class: "h-select", onchange: () => (node.value = select.value) },
        ...options.map(({ value, label, detail, disabled }) => h("option", { value, disabled }, detail ? `${label} (${detail})` : label)));
      const error = errorText(node, select);
      error.update();
      show = () => setValue(select, node.value);
      element.replaceChildren(h("label", { class: "h-setting" }, h("span", { class: "h-grow" }, label), select), error.element);
      return;
    }
    const inputs = options.map(({ value, disabled }) => h("input", { type: "radio", name: group, value, disabled, onchange: () => (node.value = value) }));
    const field = h("div", { class: `h-${style}`, role: "radiogroup", "aria-label": label },
      ...options.map((option, index) => h("label", {}, inputs[index],
        ...(style === "inline" ? optionContent(optionNodes(node)[index]!) : [h("span", {}, option.label)]))));
    const error = errorText(node, field);
    error.update();
    show = () => inputs.forEach((input) => (input.checked = input.value === node.value));
    element.replaceChildren(...(label && style === "inline" ? [h("p", { class: "h-input-label" }, label)] : []), field, error.element);
  };
  const update = () => {
    if (drawnFor !== node.element) {
      const focused = [...element.querySelectorAll<HTMLElement>("select, input")].indexOf(document.activeElement as HTMLElement);
      draw();
      if (focused >= 0) element.querySelectorAll<HTMLElement>("select, input")[focused]?.focus();
    }
    drawnFor = node.element;
    show();
  };
  update();
  return { element, update };
};

const stepper: Component = (node) => {
  const change = (by: number) => () => (node.value = String(current() + by));
  const current = () => Number.parseInt(node.value) || 0;
  const less = h("button", { type: "button", class: "h-step", onclick: change(-1) }, "−");
  const more = h("button", { type: "button", class: "h-step", onclick: change(1) }, "+");
  const label = h("span", { class: "h-grow" });
  const value = h("output", {});
  const steps = h("div", { class: "h-stepper", role: "group" }, less, value, more);
  const error = errorText(node, steps);
  const update = () => {
    const name = node.string("label") ?? "";
    setText(label, name);
    setText(value, String(current()));
    setAttribute(steps, "aria-label", name);
    setAttribute(less, "aria-label", node.words.decrease(name));
    setAttribute(more, "aria-label", node.words.increase(name));
    less.disabled = current() <= (node.number("min") ?? 0);
    more.disabled = current() >= (node.number("max") ?? Infinity);
    error.update();
  };
  update();
  return { element: h("div", { class: "h-field h-pad" }, h("div", { class: "h-setting" }, label, steps), error.element), update };
};

/** Part of the screen's bar. */
const search: Component = (node) => {
  const input = h("input", {
    type: "search", class: "h-input", enterkeyhint: "search",
    oninput: () => node.enter(input.value, input.value ? typingDelay : 0),
  });
  const update = () => {
    setAttribute(input, "name", node.string("name"));
    setAttribute(input, "placeholder", node.string("placeholder"));
    setAttribute(input, "aria-label", node.string("placeholder") ?? node.words.search);
    setValue(input, node.value);
  };
  update();
  return { element: h("div", { class: "h-search", role: "search" }, node.context.registry.iconNamed("search"), input), update };
};

export function registerInputs(registry: Registry) {
  registry
    .input("search", search)
    .input("hidden", () => h("span"))
    .input("text-field", textInput(false))
    .input("text-area", textInput(true))
    .input("date-field", dateField)
    .input("file-field", fileField)
    .input("toggle", toggle, () => "false")
    .input("picker", picker, (picker) => picker.children.find((child) => child.tag === "option" && !child.isDisabled)?.get("value") ?? "")
    .input("multi-picker", multiPicker)
    .input("stepper", stepper, (stepper) => stepper.get("min") ?? "0");
}
