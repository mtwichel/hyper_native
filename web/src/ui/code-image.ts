import { barsOf, codeOf, quietZone, type CodeKind } from "../core/codes.ts";
import { h, svgIcon } from "./dom.ts";
import type { Component } from "./registry.ts";
import { warn } from "./warning.ts";

/** A QR code or a barcode, always dark on light, since many scanners can't read it the other way. */
export const codeImage: Component = (node) => {
  const kind = node.string("kind") ?? "qr";
  const code = codeOf(kind, node.string("value") ?? "");
  if (!code) {
    const message = `<code-image> can't draw its value as ${kind}`;
    warn(node.context, message);
    return node.context.isDebug ? h("code", { class: "h-unknown" }, message) : h("div", { hidden: true });
  }
  const quiet = quietZone[kind as CodeKind];
  const isBarcode = kind === "code-128";
  const drawing = svgIcon(barsOf(code).map(([x, y, width]) => `M${x},${y}h${width}v1h${-width}z`).join(""));
  drawing.setAttribute("class", "h-code-bars");
  drawing.setAttribute("shape-rendering", "crispEdges");
  drawing.setAttribute("preserveAspectRatio", isBarcode ? "none" : "xMidYMid");
  drawing.setAttribute("viewBox", [-quiet, isBarcode ? 0 : -quiet, code[0].length + quiet * 2, isBarcode ? 1 : code.length + quiet * 2].join(" "));
  return h("div", { class: `h-code h-code-${kind}`, role: "img", "aria-label": node.string("label") || (isBarcode ? node.words.barcode : node.words.qrCode) }, drawing);
};
