import { setAttribute } from "./dom.ts";
import type { Node } from "./registry.ts";

/** Names and addresses, which corrections would spoil. */
const exactKinds = ["email", "number", "password", "code", "url", "username", "phone"];
const types: Record<string, string> = { password: "password", email: "email", url: "url", phone: "tel" };
const keyboards: Record<string, string> = { number: "decimal", code: "numeric", phone: "tel" };
const fills: Record<string, string> = { code: "one-time-code", username: "username", email: "email", url: "url", phone: "tel" };

/** The keyboard that suits what a text field is for, and what the browser can fill in. */
export function setHints(input: HTMLInputElement | HTMLTextAreaElement, node: Node, kind = "text") {
  const isProse = !exactKinds.includes(kind);
  if (input.localName === "input") setAttribute(input, "type", types[kind] ?? "text");
  setAttribute(input, "inputmode", keyboards[kind]);
  setAttribute(input, "autocomplete", fills[kind]);
  setAttribute(input, "autocapitalize", node.string("autocapitalize") ?? (isProse ? "sentences" : "none"));
  setAttribute(input, "autocorrect", node.string("autocorrect") ?? (isProse ? "on" : "off"));
  setAttribute(input, "spellcheck", isProse ? undefined : "false");
  setAttribute(input, "maxlength", kind === "phone" ? undefined : node.number("max-length"));
}

/** Moves the focus to a new field, unless the user is typing in another one. */
export function focusFirst(input: HTMLElement) {
  // Once it is on the page.
  queueMicrotask(() => {
    if (input.closest("[inert]") || document.activeElement?.matches("input, textarea, select")) return;
    input.focus();
  });
}
