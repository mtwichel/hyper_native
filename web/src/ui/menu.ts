import { h, setAttribute, setText } from "./dom.ts";
import type { Node } from "./registry.ts";
import { drawn } from "./slot.ts";

/** A button that opens a menu. `items` is read when it opens. */
export function menuButton(label: string, icon: SVGElement, items: () => Node[]) {
  const button = h("button", {
    type: "button", class: "h-button h-menu-button", title: label, "aria-haspopup": "menu", "aria-expanded": "false",
    onclick: (event: Event) => {
      event.preventDefault();
      if (button.getAttribute("aria-expanded") === "false") openMenu(button, items());
    },
  }, icon, h("span", { class: "h-label" }, label));
  return button;
}

/** Gives it another label. */
export function setMenuLabel(button: HTMLElement, label: string) {
  setAttribute(button, "title", label);
  setText(button.querySelector(".h-label")!, label);
}

function openMenu(button: HTMLElement, items: Node[]) {
  // A menu inside a menu becomes part of it.
  const flat = items.flatMap((item) => (item.element.tag === "menu" ? drawn(item.element.children).map((child) => item.at(child)) : [item]));
  const choices = flat.map((item) => h("button", {
    type: "button", role: "menuitem", tabindex: -1,
    class: `h-choice${item.string("role") === "destructive" ? " h-destructive" : ""}`,
    disabled: item.boolean("disabled") || item.isBusy,
    onclick: () => {
      close();
      item.perform();
    },
  }, item.icon("icon"), item.string("label") ?? ""));
  const menu = h("div", {
    class: "h-menu", role: "menu", popover: "auto", "aria-label": button.title,
    ontoggle: (event: ToggleEvent) => event.newState === "closed" && close(),
    onkeydown: (event: KeyboardEvent) => {
      const enabled = choices.filter((choice) => !choice.disabled);
      const index = enabled.indexOf(document.activeElement as HTMLButtonElement);
      const next = { ArrowDown: index + 1, ArrowUp: index - 1, Home: 0, End: -1 }[event.key];
      if (event.key === "Tab") close();
      if (next === undefined) return;
      event.preventDefault();
      enabled.at(next % enabled.length)?.focus();
    },
  }, ...choices);

  let isOpen = true;
  function close() {
    if (!isOpen) return;
    isOpen = false;
    const hadFocus = menu.contains(document.activeElement);
    menu.remove();
    button.setAttribute("aria-expanded", "false");
    if (hadFocus) button.focus();
  }

  // Next to the button, so that it is inside the same dialog.
  button.after(menu);
  menu.showPopover?.();
  button.setAttribute("aria-expanded", "true");
  const place = button.getBoundingClientRect();
  const { offsetWidth: width, offsetHeight: height } = menu;
  const isBelow = place.bottom + 4 + height <= innerHeight || place.top < height;
  menu.style.top = `${isBelow ? place.bottom + 4 : place.top - 4 - height}px`;
  menu.style.left = `${Math.max(8, Math.min(place.left, innerWidth - width - 8))}px`;
  choices.find((choice) => !choice.disabled)?.focus();
}
