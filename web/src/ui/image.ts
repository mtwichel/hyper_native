import type { Words } from "../core/words.ts";
import { h, setAttribute, svgIcon } from "./dom.ts";
import { overlays, pictureLabel } from "./overlays.ts";
import type { Component } from "./registry.ts";

/** From Material Icons by Google, under the Apache License 2.0. */
const broken = "M21,5v6.59l-3,-3.01 -4,4.01 -4,-4 -4,4 -3,-3.01L3,5c0,-1.1 0.9,-2 2,-2h14c1.1,0 2,0.9 2,2zM18,11.42l3,3.01L21,19c0,1.1 -0.9,2 -2,2L5,21c-1.1,0 -2,-0.9 -2,-2v-6.58l3,2.99 4,-4 4,4 4,-3.99z";

export const image: Component = (node) => {
  const picture = h("img", { decoding: "async" });
  const opener = h("button", { type: "button", class: "h-image-open", "data-control": "true", "aria-haspopup": "dialog", onclick: () => openFullScreen(picture, node.words) });
  const element = h("div", { class: "h-image" }, picture, opener);
  /** What shows when it has failed. */
  let standIn: Element | undefined;
  const updateOverlays = overlays(element);
  let state: "loading" | "loaded" | "failed" = "loading";
  const show = (next: typeof state) => {
    state = next;
    // An image that already does something can't also open.
    const isZoomable = node.boolean("zoom") && !node.element.isTappable;
    const label = pictureLabel(node.element) ?? "";
    for (const each of ["loading", "loaded", "failed"]) element.classList.toggle(`h-${each}`, each === state);
    opener.hidden = !isZoomable || state !== "loaded";
    setAttribute(opener, "aria-label", label || node.words.image);
    // The button says it, if there is one.
    picture.alt = opener.hidden ? label : "";
  };
  picture.onload = () => show("loaded");
  picture.onerror = () => show("failed");
  const update = () => {
    const shape = node.string("shape");
    const ratio = node.number("ratio") ?? 1;
    element.classList.toggle("h-circle", shape === "circle");
    element.classList.toggle("h-rounded", shape === "rounded");
    element.classList.toggle("h-contain", node.string("fit") === "contain");
    element.style.aspectRatio = String(ratio > 0 && shape !== "circle" ? ratio : 1);
    const asset = node.image("asset");
    const source = asset ?? node.url("src")?.href;
    setAttribute(picture, "loading", asset === undefined && "lazy");
    const other = node.image("fallback-asset");
    standIn?.remove();
    standIn = other === undefined ? node.icon("fallback-icon") ?? svgIcon(broken) : h("img", { src: other, alt: "" });
    standIn.classList.add("h-stand-in");
    picture.after(standIn);
    if (!source) state = "failed";
    else if (picture.getAttribute("src") !== source) state = "loading";
    setAttribute(picture, "src", source);
    show(state);
    updateOverlays(node);
  };
  update();
  return { element, update };
};

/** Shows a picture over everything else, to look at it closely. */
function openFullScreen(picture: HTMLImageElement, words: Words) {
  const label = picture.closest(".h-image")?.querySelector(".h-image-open")?.getAttribute("aria-label") ?? words.image;
  const large = h("img", { src: picture.src, alt: label, draggable: "false" });
  const pointers = new Map<number, { x: number; y: number }>();
  let zoom: Zoom = { scale: 1, x: 0, y: 0 };
  const change = (by: number, at: { x: number; y: number }, pan = { x: 0, y: 0 }) => {
    zoom = zoomBy(zoom, by, at, pan, { width: dialog.clientWidth, height: dialog.clientHeight });
    large.style.transform = `translate(${zoom.x}px, ${zoom.y}px) scale(${zoom.scale})`;
  };
  /** The middle of the fingers, and how far they are apart. */
  const grip = () => {
    const [a, b = a] = [...pointers.values()];
    return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, spread: Math.hypot(a.x - b.x, a.y - b.y) };
  };
  const release = (event: PointerEvent) => void pointers.delete(event.pointerId);
  const close = () => {
    dialog.close();
    dialog.remove();
  };
  const dialog = h("dialog", {
    class: "h-zoom", "aria-label": label,
    oncancel: (event: Event) => {
      event.preventDefault();
      close();
    },
    onwheel: (event: WheelEvent) => {
      event.preventDefault();
      change(Math.exp(-event.deltaY / (event.ctrlKey ? 100 : 400)), { x: event.clientX, y: event.clientY });
    },
    ondblclick: (event: MouseEvent) => change(zoom.scale > 1 ? 0 : 2.5, { x: event.clientX, y: event.clientY }),
    onpointerdown: (event: PointerEvent) => {
      if ((event.target as Element).closest("button")) return;
      dialog.setPointerCapture?.(event.pointerId);
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    },
    onpointermove: (event: PointerEvent) => {
      if (!pointers.has(event.pointerId) || pointers.size > 2) return;
      const before = grip();
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      const after = grip();
      change(before.spread && after.spread ? after.spread / before.spread : 1, after, { x: after.x - before.x, y: after.y - before.y });
    },
    onpointerup: release, onpointercancel: release,
  }, large, h("button", { type: "button", class: "h-button h-secondary h-zoom-close", onclick: close }, words.close));
  picture.closest(".h-app")?.append(dialog);
  dialog.showModal();
}

/** How a picture is enlarged, and how far its middle is from that of the screen. */
export interface Zoom {
  scale: number;
  x: number;
  y: number;
}

/** Keeps what is under `at` there, and the picture's edges at or beyond those of the screen. */
export function zoomBy(
  { scale, x, y }: Zoom, by: number, at: { x: number; y: number }, pan: { x: number; y: number }, screen: { width: number; height: number },
): Zoom {
  const next = Math.min(5, Math.max(1, scale * by));
  const move = (from: number, offset: number, pan: number, size: number) => {
    const most = (size * (next - 1)) / 2;
    const moved = from - size / 2 - (from - size / 2 - offset) * (next / scale) + pan;
    return Math.min(most, Math.max(-most, moved));
  };
  return { scale: next, x: move(at.x, x, pan.x, screen.width), y: move(at.y, y, pan.y, screen.height) };
}
