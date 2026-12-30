import type { HyperElement } from "../core/element.ts";

/** Tags that are part of their parent rather than something to draw. */
export const parts = new Set(["fallback", "option", "swipe-actions", "toolbar", "search", "hidden"]);

export type Keyed = readonly [key: string, element: HyperElement];

/**
 * What to draw, in order, with a key that keeps each one's state across swaps. A slot gives way to what
 * is in it, without changing the keys of what comes after.
 */
export function keyed(elements: readonly HyperElement[], hasParts = false): Keyed[] {
  const seen = new Set<string>();
  const open = (prefix: string, elements: readonly HyperElement[]): Keyed[] =>
    elements.flatMap((element, index) => {
      if (parts.has(element.tag) && !hasParts) return [];
      const { id, tag } = element;
      const isNew = id !== undefined && id !== "" && !seen.has(id);
      if (isNew) seen.add(id);
      const key = isNew ? `#${id}` : `${prefix}${tag}/${index}`;
      return tag === "slot" ? open(`${key}/`, element.children) : [[key, element] as const];
    });
  return open("", elements);
}

export const drawn = (elements: readonly HyperElement[]) => keyed(elements).map(([, element]) => element);
