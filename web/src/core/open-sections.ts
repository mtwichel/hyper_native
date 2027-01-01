import type { HyperElement } from "./element.ts";

/** Whether a tap on its header opens and closes a section. It needs one for that. */
export const isCollapsible = (element: HyperElement) =>
  element.tag === "section" && element.get("collapsible") === "true" && !!element.get("header");

/** Which collapsible sections of a screen are open. A section that comes back with the same `id` or header is the same one. */
export class OpenSections {
  private states = new Map<string, { isOpen: boolean; errors: string }>();

  isOpen(section: HyperElement): boolean {
    if (!isCollapsible(section)) return true;
    const key = keyOf(section);
    const errors = errorsIn(section);
    const state = this.states.get(key);
    // An error that is new has to be seen. The section then stays open once it is gone.
    if (errors && errors !== state?.errors) this.states.set(key, { isOpen: true, errors });
    else if (state) state.errors = errors;
    return this.states.get(key)?.isOpen ?? section.get("expanded") === "true";
  }

  toggle(section: HyperElement) {
    this.states.set(keyOf(section), { isOpen: !this.isOpen(section), errors: errorsIn(section) });
  }
}

const keyOf = (section: HyperElement) => (section.id ? `#${section.id}` : section.get("header")!);

/** Different for every error the server sends. */
const errorsIn = (element: HyperElement): string =>
  (element.get("error") ? `${element.uid}:${element.get("error")};` : "") + element.children.map(errorsIn).join("");
