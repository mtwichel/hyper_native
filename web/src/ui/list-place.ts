import type { HyperElement } from "../core/element.ts";
import { drawn } from "./slot.ts";

export const misplacedList =
  "A <list> scrolls with its screen if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, where the other clients draw all of it at once.";

/** This client can draw a list anywhere, but a server should hear about those that others can't. */
export const hasMisplacedList = (elements: readonly HyperElement[]): boolean =>
  drawn(elements).some((element) => (element.tag === "form" ? hasMisplacedList(element.children) : holdsList(element.children)));

/** Whether the rows go from edge to edge. A screen draws all its lists alike, so every one has to say so. */
export const isPlain = (elements: readonly HyperElement[]): boolean => {
  const lists = listsOf(elements);
  return lists.length > 0 && lists.every((list) => list.get("style") === "plain");
};

const listsOf = (elements: readonly HyperElement[]): HyperElement[] =>
  drawn(elements).flatMap((element) => (element.tag === "list" ? [element] : element.tag === "form" ? listsOf(element.children) : []));

const holdsList = (elements: readonly HyperElement[]): boolean =>
  drawn(elements).some((element) => element.tag === "list" || holdsList(element.children));
