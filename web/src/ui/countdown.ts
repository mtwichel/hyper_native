import { clockText, delayOf, secondsLeft, spokenTime } from "../core/timers.ts";
import { toneClass } from "./card.ts";
import { h, setAttribute, setText } from "./dom.ts";
import type { Component } from "./registry.ts";

/** The time that is left, as text or as a bar. Its request is sent by its screen. */
export const countdown: Component = (node) => {
  const text = h("span");
  const value = h("div", { class: "h-progress-value" });
  const bar = h("div", { class: "h-progress" }, value);
  // A screen reader reads a timer when the user goes there, and not whenever it changes.
  const element = h("div", { role: "timer" }, text, bar);
  let timer: ReturnType<typeof setTimeout> | undefined;
  const update = () => {
    clearTimeout(timer);
    const whole = delayOf(node.element) ?? 0;
    const end = node.screen.timers.get(node.element.uid)?.at;
    const time = end === undefined ? whole : end - Date.now();
    const seconds = secondsLeft(time);
    const isBar = node.string("style") === "bar";
    const total = node.number("total") ?? whole / 1000;
    element.className = `h-countdown${toneClass(node)}${node.isRow ? " h-pad" : ""}`;
    text.hidden = isBar;
    bar.hidden = !isBar;
    setText(text, clockText(seconds));
    value.style.width = `${total > 0 ? Math.min(1, seconds / total) * 100 : 0}%`;
    setAttribute(element, "aria-label", `${node.string("label") ?? node.words.timeLeft}: ${spokenTime(seconds, node.words)}`);
    // When the next second begins.
    if (end !== undefined && seconds > 0) timer = setTimeout(update, Math.max(50, time - (seconds - 1) * 1000));
  };
  update();
  document.addEventListener("visibilitychange", update);
  return {
    element, update,
    remove: () => {
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", update);
    },
  };
};
