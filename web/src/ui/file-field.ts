import { h, setAttribute, setText } from "./dom.ts";
import { errorText, newId } from "./inputs.ts";
import type { Component } from "./registry.ts";

/** The browser's own picker offers photos and files, on a phone too. */
export const fileField: Component = (node) => {
  const input = h("input", {
    type: "file", class: "h-file-input",
    onchange: () => {
      const file = input.files?.[0];
      // So that choosing the same file again counts.
      input.value = "";
      if (file) node.pick(file);
    },
  });
  const label = h("span", { class: "h-input-label", id: newId() });
  const name = h("span", { class: "h-grow h-file-name", id: newId() });
  const clear = h("button", { type: "button", class: "h-button", onclick: () => node.pick(undefined) },
    node.iconNamed("close"));
  const value = h("div", { class: "h-progress-value" });
  const bar = h("div", { class: "h-progress", role: "progressbar" }, value);
  const error = errorText(node, input);
  const update = () => {
    setAttribute(input, "accept", node.string("accept"));
    setAttribute(input, "name", node.string("name"));
    setText(label, node.string("label") ?? "");
    label.hidden = !label.textContent;
    setAttribute(input, "aria-labelledby", label.hidden ? undefined : `${label.id} ${name.id}`);
    setText(name, node.value || (node.string("placeholder") ?? node.words.chooseFile));
    setAttribute(clear, "aria-label", node.words.removeFile);
    clear.hidden = !node.file || node.progress !== undefined;
    setAttribute(bar, "aria-label", node.words.sending);
    bar.hidden = node.progress === undefined;
    const percent = Math.round((node.progress ?? 0) * 100);
    setAttribute(bar, "aria-valuenow", percent);
    value.style.width = `${percent}%`;
    error.update();
  };
  update();
  const box = h("label", { class: "h-input h-file" }, input, node.iconNamed("add"), name);
  return { element: h("div", { class: "h-field h-pad" }, label, h("div", { class: "h-setting" }, box, clear), bar, error.element), update };
};
