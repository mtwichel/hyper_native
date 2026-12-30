import type { Message } from "../core/message.ts";
import { h } from "./dom.ts";

/** The app's brief message. It stays while screens and sheets come and go under it. */
export class Toast {
  private shown?: Message;
  private element?: HTMLElement;
  private timer?: ReturnType<typeof setTimeout>;

  /** `place` is what lies on top now, since anything outside an open dialog can't be seen or read aloud. */
  update(message: Message | undefined, place: HTMLElement, bottom: number) {
    if (message !== this.shown) {
      this.remove();
      this.shown = message;
      if (message) this.show(message);
    }
    if (!this.element) return;
    this.element.style.bottom = `${bottom + 20}px`;
    if (this.element.parentNode !== place) place.append(this.element);
  }

  remove() {
    clearTimeout(this.timer);
    this.element?.remove();
    this.element = undefined;
  }

  private show({ text, tone, link }: Message) {
    this.element = h("div", { class: `h-toast${tone ? ` h-toast-${tone}` : ""}`, role: "alert" }, text,
      link && h("a", { href: link.url.href, target: "_blank", rel: "noopener", onclick: () => this.remove() }, link.label));
    // Longer for more to read.
    this.timer = setTimeout(() => this.remove(), Math.max(link ? 20_000 : 5000, text.length * 70));
  }
}
