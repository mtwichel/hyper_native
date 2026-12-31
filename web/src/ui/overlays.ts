import type { HyperElement } from "../core/element.ts";
import { h } from "./dom.ts";
import type { Node } from "./registry.ts";
import { drawn } from "./slot.ts";

// What can be on top of an image: a badge in a corner, and a progress bar along the lower edge.

export const corners = ["top-leading", "top-trailing", "bottom-leading", "bottom-trailing"];

const badgesOf = (image: HyperElement) => drawn(image.children).filter((child) => child.tag === "badge");

export const badgesIn = (corner: string, image: HyperElement) =>
  badgesOf(image).filter((badge) => (corners.includes(badge.get("corner") ?? "") ? badge.get("corner") : "bottom-trailing") === corner);

/** A circle has no lower edge. */
export const progressBar = (image: HyperElement) =>
  image.get("shape") === "circle" ? undefined
    : drawn(image.children).find((child) => child.tag === "progress" && percentOf(child) !== undefined);

/** From 0 to 100. */
export function percentOf(progress: HyperElement): number | undefined {
  const value = progress.get("value")?.trim() ? Number(progress.get("value")) : NaN;
  return Number.isFinite(value) ? Math.round(Math.min(1, Math.max(0, value)) * 100) : undefined;
}

/** What a screen reader says of an image, with all that is on it. */
export function pictureLabel(image: HyperElement): string | undefined {
  const bar = progressBar(image);
  const parts = [image.get("label"), ...badgesOf(image).map((badge) => badge.text), bar && `${percentOf(bar)}%`];
  return parts.filter(Boolean).join(", ") || undefined;
}

/** Puts them in the HTML of an image. They are part of it: it has the taps, and is read with them. */
export function overlays(picture: HTMLElement): (node: Node) => void {
  const places = corners.map((corner) => h("div", { class: "h-corner", "data-overlay": corner, "aria-hidden": "true" }));
  const edge = h("div", { class: "h-image-progress", "data-overlay": "progress", "aria-hidden": "true" });
  return (node) => {
    const bar = progressBar(node.element);
    places.forEach((place, index) => node.fill(place, badgesIn(corners[index], node.element), `${corners[index]}/`));
    node.fill(edge, bar ? [bar] : [], "progress/");
    for (const place of [...places, edge]) {
      if (!place.childElementCount) place.remove();
      else if (!place.parentNode) picture.append(place);
    }
  };
}
