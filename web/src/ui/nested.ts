import type { HyperElement } from "../core/element.ts";
import { isCollapsible } from "../core/open-sections.ts";
import type { Registry } from "./registry.ts";
import { parts } from "./slot.ts";

/** Whether something inside an element has taps of its own. */
export function holdsControl(element: HyperElement, registry: Registry): boolean {
  return element.children.some((child) => {
    if (child.tag === "fallback") return !registry.lookUp(element.tag) && holdsControl(child, registry);
    if (parts.has(child.tag)) return false;
    const opens = child.tag === "image" && child.get("zoom") === "true";
    const plays = child.tag === "video" && child.get("controls") !== "none";
    return child.isTappable || opens || plays || isCollapsible(child) || registry.lookUp(child.tag)?.handlesTaps || holdsControl(child, registry);
  });
}

/** What a screen reader calls a control that lies behind what it shows. */
export function nameOf(element: HyperElement, shown: Element) {
  const title = element.get("title") ?? element.get("label");
  if (title === undefined) return textOf(shown) || undefined;
  return [title, element.get("subtitle"), element.get("message"), element.get("detail")].filter(Boolean).join(", ");
}

/** All text but that of the controls inside. */
function textOf(element: Element): string {
  // A sentence needs the words of its links.
  if (element.classList.contains("h-text")) return element.textContent?.trim() ?? "";
  const texts = [...element.childNodes].map((node) => {
    if (node.nodeType === 3) return node.nodeValue ?? "";
    if (node.nodeType !== 1 || (node as Element).hasAttribute("data-control")) return "";
    // The name of the picture has these already.
    if ((node as Element).hasAttribute("data-overlay")) return "";
    const { localName } = node as Element;
    if (localName === "img") return (node as HTMLImageElement).alt;
    return localName === "video" ? (node as Element).getAttribute("aria-label") ?? "" : textOf(node as Element);
  });
  return texts.map((text) => text.trim()).filter(Boolean).join(" ");
}
