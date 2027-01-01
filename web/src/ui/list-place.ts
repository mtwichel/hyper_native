import type { HyperElement } from "../core/element.ts";
import { drawn } from "./slot.ts";

export const misplacedList =
  "A <list> or <grid> scrolls with its screen if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, where the other clients draw all of it at once.";

/** This client can draw a list anywhere, but a server should hear about those that others can't. */
export const hasMisplacedList = (elements: readonly HyperElement[], hasOwnGrid = false): boolean =>
  drawn(elements).some((element) =>
    element.tag === "form" ? hasMisplacedList(element.children, hasOwnGrid) : holdsList(element.children, hasOwnGrid));

/** Whether the rows go from edge to edge. A screen draws all its lists alike, so every one has to say so. */
export const isPlain = (elements: readonly HyperElement[]): boolean => {
  const lists = listsOf(elements);
  return lists.length > 0 && lists.every((list) => list.get("style") === "plain");
};

/**
 * Whether what a screen begins with is a picture that goes up to the top of the display. A search has its place in
 * the bar, which then stays as it is.
 */
export const reachesTop = (content: HyperElement | undefined): boolean => {
  const bar = content?.get("bar");
  if (!content || (bar !== "hidden" && (bar !== "overlay" || content.children.some((child) => child.tag === "search")))) return false;
  const first = (elements: readonly HyperElement[]): HyperElement | undefined => {
    const [element] = drawn(elements).filter((element) => element.tag !== "toolbar" && element.tag !== "search");
    return element?.tag === "form" ? first(element.children) : element;
  };
  return first(content.children)?.tag === "image";
};

const listsOf = (elements: readonly HyperElement[]): HyperElement[] =>
  drawn(elements).flatMap((element) => (element.tag === "list" ? [element] : element.tag === "form" ? listsOf(element.children) : []));

const holdsList = (elements: readonly HyperElement[], hasOwnGrid: boolean): boolean =>
  drawn(elements).some((element) =>
    element.tag === "list" || (element.tag === "grid" && !hasOwnGrid) || holdsList(element.children, hasOwnGrid));
