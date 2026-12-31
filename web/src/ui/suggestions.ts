import { suggestions } from "../core/options.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { newId } from "./inputs.ts";
import type { Node } from "./registry.ts";

/** The options under a text field that fit what the user types. The focus stays in the field. */
export function suggestionList(node: Node, input: HTMLInputElement | HTMLTextAreaElement) {
  const list = h("ul", { class: "h-suggestions", role: "listbox", id: newId() });
  // Says how many there are, which a listbox does not.
  const count = h("span", { class: "h-spoken", role: "status" });
  let isOpen = false;
  let active = -1;
  let shows = "";

  const update = () => {
    const found = isOpen ? suggestions(node.element, node.value) : [];
    const now = JSON.stringify(found);
    if (now !== shows) {
      shows = now;
      active = -1;
      list.replaceChildren(...found.map((option) => h("li", {
        role: "option", id: newId(), class: "h-choice",
        // Before the field loses the focus.
        onpointerdown: (event: Event) => event.preventDefault(),
        onclick: () => {
          isOpen = false;
          node.chooseOption(option);
          update();
        },
      }, option.label)));
      setText(count, found.length ? `${found.length} ${found.length === 1 ? "suggestion" : "suggestions"}` : "");
    }
    list.hidden = !found.length;
    for (const [index, choice] of [...list.children].entries()) setAttribute(choice, "aria-selected", String(index === active));
    const isCombobox = node.element.children.some((child) => child.tag === "option") || node.string("get") !== undefined;
    setAttribute(input, "role", isCombobox && "combobox");
    setAttribute(input, "aria-autocomplete", isCombobox && "list");
    setAttribute(input, "aria-expanded", isCombobox && String(!!found.length));
    setAttribute(input, "aria-controls", isCombobox && list.id);
    setAttribute(input, "aria-activedescendant", list.children[active]?.id);
    // The browser would lay its own suggestions over these.
    if (isCombobox) setAttribute(input, "autocomplete", "off");
  };
  const close = () => {
    isOpen = false;
    update();
  };
  input.addEventListener("blur", close);

  return {
    elements: [list, count],
    update,
    /** Before the field stores what was typed. */
    open: () => (isOpen = true),
    /** Whether the key was meant for the list. */
    handleKey(event: KeyboardEvent) {
      const { length } = list.children;
      if (list.hidden || !length || event.isComposing) return false;
      if (event.key === "ArrowDown") active = (active + 1) % length;
      else if (event.key === "ArrowUp") active = (active <= 0 ? length : active) - 1;
      else if (event.key === "Enter" && active >= 0) (list.children[active] as HTMLElement).click();
      // Or it would close the sheet around the field.
      else if (event.key === "Escape") isOpen = false;
      else return false;
      event.preventDefault();
      event.stopPropagation();
      update();
      return true;
    },
  };
}
