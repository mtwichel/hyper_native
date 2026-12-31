import type { HyperElement } from "../core/element.ts";
import { drawn } from "./slot.ts";

export const misplacedList =
  "A <list> or <grid> scrolls with its screen if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, where the other clients draw all of it at once.";

/** This client can draw a list anywhere, but a server should hear about those that others can't. */
export const hasMisplacedList = (elements: readonly HyperElement[], hasOwnGrid = false): boolean =>
  drawn(elements).some((element) =>
    element.tag === "form" ? hasMisplacedList(element.children, hasOwnGrid) : holdsList(element.children, hasOwnGrid));

const holdsList = (elements: readonly HyperElement[], hasOwnGrid: boolean): boolean =>
  drawn(elements).some((element) =>
    element.tag === "list" || (element.tag === "grid" && !hasOwnGrid) || holdsList(element.children, hasOwnGrid));
