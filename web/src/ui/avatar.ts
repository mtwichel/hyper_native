import { h } from "./dom.ts";
import type { Component, Node } from "./registry.ts";

const sizeOf = (node: Node) => (/^(small|large)$/.test(node.string("size") ?? "") ? node.string("size") : "medium");
/** One thing to a screen reader, which then ignores what is inside. */
const named = (label: string) => (label ? { role: "img", "aria-label": label } : { "aria-hidden": "true" });

function circle(node: Node, attributes = {}) {
  const letters = initials(node.string("name") ?? "");
  const element = h("span", { class: "h-avatar", ...attributes }, letters || node.context.registry.iconNamed("person"));
  const source = node.image("asset") ?? node.url("src")?.href;
  const other = node.image("fallback-asset");
  const standIn = other === undefined ? node.icon("fallback-icon") : h("img", { alt: "", src: other });
  if (!source && standIn) element.replaceChildren(standIn);
  if (source) {
    const picture = h("img", {
      alt: "", decoding: "async", onload: () => element.replaceChildren(picture),
      onerror: () => (standIn ? element.replaceChildren(standIn) : picture.remove()),
    });
    picture.src = source;
    // On top of the letters, which show until it is there.
    element.append(picture);
  }
  return element;
}

export const avatar: Component = (node) =>
  circle(node, { class: `h-avatar h-avatar-${sizeOf(node)}`, ...named(node.string("name") ?? "") });

/** People who overlap, and how many more there are. */
export const avatarStack: Component = (node) => {
  const people = node.element.children.filter((child) => child.tag === "avatar");
  const shown = people.slice(0, Math.max(1, Math.trunc(node.number("max") ?? 5)));
  const more = people.length - shown.length;
  const names = people.map((person) => person.get("name")).filter(Boolean).join(", ");
  return h("div", { class: `h-avatars h-avatar-${sizeOf(node)}`, ...named(names) },
    ...shown.map((person) => circle(node.at(person))),
    more > 0 && h("span", { class: "h-avatar" }, `+${more}`));
};

/** The first letters of the first and the last word, such as `AL` for "Ada King Lovelace". */
export function initials(name: string) {
  const words = name.split(/\s+/).filter(Boolean);
  const letters = new Intl.Segmenter();
  return (words.length > 1 ? [words[0], words.at(-1)!] : words)
    .map((word) => [...letters.segment(word)][0].segment.toUpperCase()).join("");
}
