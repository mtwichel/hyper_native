import { h, setAttribute, svgIcon } from "./dom.ts";
import type { Component } from "./registry.ts";

/** From Material Icons by Google, under the Apache License 2.0. */
const broken = "M21,6.5l-4,4V7c0,-0.55 -0.45,-1 -1,-1H9.82L21,17.18V6.5zM3.27,2L2,3.27 4.73,6H4c-0.55,0 -1,0.45 -1,1v10c0,0.55 0.45,1 1,1h12c0.21,0 0.39,-0.08 0.54,-0.18L19.73,21 21,19.73 3.27,2z";

/** How much of a video has to be in view for it to play. */
const enough = 0.2;

export const video: Component = (node) => {
  const { app, watchers } = node.context;
  const player = h("video", { playsinline: true });
  const element = h("div", { class: "h-video" }, player, svgIcon(broken));
  let source: string | undefined;
  let isInView = typeof IntersectionObserver === "undefined";
  /** Whether to play as soon as the user can see it. */
  let isWaiting = false;

  const isVisible = () => {
    // These lie over everything, or beside it.
    if (document.fullscreenElement === player || (document.pictureInPictureElement ?? null) === player) return true;
    // An iPhone says it only here.
    const { webkitPresentationMode: mode = "inline" } = player as { webkitPresentationMode?: string };
    if (mode !== "inline") return true;
    return isInView && node.screen === app.visibleScreen;
  };
  const follow = () => {
    if (!isVisible()) {
      if (player.paused) return;
      isWaiting = node.boolean("autoplay");
      player.pause();
    } else if (isWaiting) {
      isWaiting = false;
      // A browser may refuse, such as to save power. Then the controls are there.
      player.play().catch(() => {});
    }
  };
  const show = (state: "loading" | "loaded" | "failed") => {
    for (const each of ["loading", "loaded", "failed"]) element.classList.toggle(`h-${each}`, each === state);
  };
  player.addEventListener("loadedmetadata", () => show("loaded"));
  player.addEventListener("error", () => show("failed"));
  // Also for the keys of a keyboard, which can start one that is out of view.
  player.addEventListener("play", follow);

  const observer = typeof IntersectionObserver === "undefined" ? undefined : new IntersectionObserver((entries) => {
    isInView = entries.at(-1)!.intersectionRatio >= enough;
    follow();
  }, { threshold: enough });
  observer?.observe(element);
  watchers.add(follow);

  const update = () => {
    const ratio = node.number("ratio") ?? 0;
    const label = node.string("label");
    const isAutomatic = node.boolean("autoplay");
    const hasControls = node.string("controls") !== "none" && !node.element.isTappable;
    element.style.aspectRatio = String(ratio > 0 ? ratio : 16 / 9);
    element.classList.toggle("h-rounded", node.string("shape") === "rounded");
    element.classList.toggle("h-filled", node.string("fit") === "cover");
    player.loop = node.boolean("loop");
    setAttribute(player, "controls", hasControls);
    setAttribute(player, "data-control", hasControls && "true");
    setAttribute(player, "aria-label", label);
    setAttribute(player, "aria-hidden", !label && !hasControls && "true");
    const poster = node.url("poster")?.href;
    setAttribute(player, "poster", poster);
    const next = node.url("src")?.href;
    if (next === source && next) return;
    source = next;
    isWaiting = isAutomatic && !globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    player.muted = isAutomatic;
    player.preload = poster && !isWaiting ? "none" : "metadata";
    show(next ? (poster ? "loaded" : "loading") : "failed");
    // Without a time, Safari on a phone shows nothing of a video until it plays.
    setAttribute(player, "src", next && (poster || isAutomatic || next.includes("#") ? next : `${next}#t=0.001`));
    follow();
  };
  update();
  return {
    element,
    update,
    remove: () => {
      observer?.disconnect();
      watchers.delete(follow);
      player.pause();
      // Ends its download too.
      player.removeAttribute("src");
      player.load();
    },
  };
};
