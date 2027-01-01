import type { HyperElement } from "../core/element.ts";
import type { Layer, Screen } from "../core/navigation.ts";
import type { Words } from "../core/words.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { menuButton, setMenuLabel } from "./menu.ts";
import { Node, type Context } from "./registry.ts";
import { drawn } from "./slot.ts";
import { hasMisplacedList, isPlain, misplacedList, reachesTop } from "./list-place.ts";
import { Children } from "./view.ts";
import { warn } from "./warning.ts";

/** One screen: its bar, its content, and what lies over them. */
export class ScreenView {
  readonly element: HTMLElement;
  private title = h("h1", { class: "h-title", tabindex: -1 });
  private customTitle = h("div", { class: "h-title" });
  private largeTitle = h("div", { class: "h-large-title", "aria-hidden": "true" });
  private leading = h("div", { class: "h-bar-items" });
  private actions = h("div", { class: "h-bar-items" });
  private bar: HTMLElement;
  private reachesTop = false;
  private back: HTMLElement;
  private more: HTMLElement;
  private isSheet: boolean;
  private search = h("div", { class: "h-search-bar" });
  private notice = h("p", { class: "h-notice", role: "status" });
  private body = h("div", { class: "h-body" });
  private status = h("div", { class: "h-status" });
  private floating = h("div", { class: "h-floating" });
  private pinned = h("div", { class: "h-pinned" });
  private bottom = h("footer", { class: "h-bottom" });
  private scroller: HTMLElement;
  private children: Children;
  private secondary: HyperElement[] = [];
  private shownStatus = "";
  private timer?: ReturnType<typeof setTimeout>;

  constructor(private context: Context, private screen: Screen, private layer: Layer) {
    const { app, registry } = context;
    this.children = new Children(context, screen);
    const isPushed = () => layer.path.includes(screen);
    const isSheet = this.isSheet = layer.parent !== undefined && layer.root === screen;
    this.back = h("button", {
      type: "button", class: "h-button h-has-icon",
      onclick: () => {
        if (isPushed()) void app.setPath(layer.path.slice(0, layer.path.indexOf(screen)), layer);
        else if (layer.parent) void app.dismiss(layer.parent);
      },
    }, registry.iconNamed(isSheet ? "close" : "back"), h("span", { class: "h-label" }));
    this.more = h("div", { class: "h-menu-anchor" },
      menuButton(app.words.more, registry.iconNamed("more")!, () => this.secondary.map((element) => new Node(element, screen, context))));
    this.scroller = h("div", { class: "h-scroller", onscroll: () => this.onScroll() },
      this.largeTitle, this.search, this.notice, this.body, this.status);
    this.bar = h("header", { class: "h-bar" },
      h("div", { class: "h-bar-start" }, this.back, this.leading),
      this.title, this.customTitle,
      h("div", { class: "h-bar-end" }, this.actions, this.more));
    this.element = h("section", { class: "h-screen" }, this.bar,
      this.scroller, this.floating, this.pinned, this.bottom);
    this.update();
  }

  /** The large title gives way to the one in the bar, and so does a picture behind it. */
  private onScroll() {
    const isPast = this.reachesTop
      ? this.body.querySelector(".h-image")!.getBoundingClientRect().bottom <= this.bar.getBoundingClientRect().bottom
      : this.scroller.scrollTop > 36;
    this.element.classList.toggle("h-scrolled", isPast);
  }

  /** The words may have changed since it was last drawn. */
  private updateWords() {
    const { words } = this.context.app;
    const back = this.isSheet ? words.close : words.back;
    setAttribute(this.back, "title", back);
    setText(this.back.querySelector(".h-label")!, back);
    setMenuLabel(this.more.querySelector(".h-menu-button")!, words.more);
  }

  update() {
    const { screen, layer } = this;
    this.updateWords();
    const { content } = screen;
    const items = (content?.children ?? []).filter((child) => child.tag === "toolbar").flatMap((toolbar) => drawn(toolbar.children));
    const placed = (...placements: string[]) => items.filter((item) => placements.includes(item.get("placement") ?? "primary"));
    const [leading, title, bottom] = [placed("cancel", "leading"), placed("title").slice(0, 1), placed("bottom")];
    const [floating, pinned] = [placed("floating"), placed("pinned")];
    const search = content?.children.find((child) => child.tag === "search");
    this.secondary = placed("secondary");

    if (hasMisplacedList(content?.children ?? [], this.context.registry.hasOwnGrid)) warn(this.context, misplacedList);
    this.children.pass(() => {
      this.children.fill(this.leading, leading, { prefix: "leading/" });
      this.children.fill(this.actions, placed("primary", "confirm"), { prefix: "actions/" });
      this.children.fill(this.customTitle, title, { prefix: "title/" });
      this.children.fill(this.floating, floating, { prefix: "floating/" });
      this.children.fill(this.pinned, pinned, { prefix: "pinned/" });
      this.children.fill(this.bottom, bottom, { prefix: "bottom/" });
      this.children.fill(this.search, search ? [search] : [], { prefix: "search/", hasParts: true });
      this.children.fill(this.body, content?.children ?? []);
    });

    this.body.classList.toggle("h-plain-lists", isPlain(content?.children ?? []));
    this.reachesTop = reachesTop(content);
    this.element.classList.toggle("h-under-bar", this.reachesTop);
    this.element.classList.toggle("h-no-bar", content?.get("bar") === "hidden");
    this.back.hidden = leading.length > 0 || !(layer.path.includes(screen) || layer.parent);
    this.more.hidden = this.secondary.length === 0;
    this.search.hidden = !search;
    this.floating.hidden = floating.length === 0;
    this.pinned.hidden = pinned.length === 0;
    this.body.style.setProperty("--h-floating", `${floating.length * 64}px`);
    this.bottom.hidden = bottom.length === 0;
    this.body.hidden = !content;
    this.customTitle.hidden = title.length === 0;
    this.title.classList.toggle("h-hidden", title.length > 0);
    const isLarge = content?.get("title-display") === "large" && title.length === 0 && !this.reachesTop;
    this.element.classList.toggle("h-large", isLarge);
    this.largeTitle.hidden = !isLarge;
    setText(this.title, screen.title);
    setText(this.largeTitle, screen.title);
    setAttribute(this.element, "aria-label", screen.title || undefined);
    this.onScroll();
    this.updateNotice();
    this.updateStatus();
    this.ask();
    this.schedule();
  }

  /** Waits for what is due next. While the page is hidden nothing is, and then it all is when the user returns. */
  private schedule() {
    clearTimeout(this.timer);
    const wait = this.context.app.untilDue(this.screen);
    if (wait === undefined || document.hidden) return;
    this.timer = setTimeout(() => {
      if (!document.hidden) void this.context.app.runDue(this.screen);
      this.schedule();
      // A longer wait would end at once.
    }, Math.min(wait, 2 ** 31 - 1));
  }

  /** How much the buttons at the bottom cover. */
  get bottomHeight() {
    return this.bottom.offsetHeight + this.pinned.offsetHeight + this.floating.childElementCount * 64;
  }

  focus() {
    this.title.focus({ preventScroll: true });
  }

  remove() {
    clearTimeout(this.timer);
    this.children.remove();
    this.element.remove();
  }

  /** Says that a screen is old, because the server can't be reached. */
  private updateNotice() {
    const since = this.screen.outdatedSince;
    this.notice.hidden = !since;
    if (!since) return;
    const isToday = since.toDateString() === new Date().toDateString();
    const time = since.toLocaleString(undefined, { hour: "numeric", minute: "2-digit", ...(isToday ? {} : { month: "short", day: "numeric" }) });
    setText(this.notice, this.context.app.words.showingOld(time));
  }

  private updateStatus() {
    const { phase, content, failure } = this.screen;
    const { words } = this.context.app;
    const reason = failure?.() ?? "";
    const status = content || phase === "idle" ? "" : `${phase === "failed" ? `failed ${reason}` : "loading"} ${this.context.wordsKey}`;
    if (status === this.shownStatus) return;
    this.shownStatus = status;
    this.status.replaceChildren(...(!status ? [] : [
      phase === "failed" ? failureView(reason, words, () => void this.context.app.load(this.screen)) : loadingView(words),
    ]));
  }

  /** Shows a question or an error, once. */
  private ask() {
    const { confirming, errorMessage } = this.screen;
    this.screen.confirming = undefined;
    this.screen.errorMessage = undefined;
    if (confirming) this.confirm(confirming);
    if (errorMessage) {
      this.element.querySelector(":scope > .h-toast")?.remove();
      const toast = h("div", { class: "h-toast", role: "alert" }, errorMessage);
      toast.style.bottom = `${this.bottomHeight + 20}px`;
      this.element.append(toast);
      setTimeout(() => toast.remove(), 5000);
    }
  }

  private confirm(element: HyperElement) {
    const close = () => {
      dialog.close();
      dialog.remove();
    };
    const id = `h-question-${element.uid}`;
    this.element.querySelector(":scope > .h-alert")?.remove();
    const { title, message, button } = element.question!;
    const { words } = this.context.app;
    const about = message && `${id}-about`;
    const dialog = h("dialog", { class: "h-alert", role: "alertdialog", "aria-labelledby": id, "aria-describedby": about, oncancel: (event: Event) => {
      event.preventDefault();
      close();
    } },
      h("p", { id, class: "h-alert-title" }, title),
      about && h("p", { id: about, class: "h-alert-message" }, message),
      h("div", { class: "h-alert-buttons" },
        h("button", { type: "button", class: "h-button", onclick: close }, words.cancel),
        h("button", {
          type: "button", class: `h-button${element.get("role") === "destructive" ? " h-destructive" : ""}`,
          onclick: () => {
            close();
            void this.context.app.perform(element, this.screen);
          },
        }, button ?? words.ok)));
    this.element.append(dialog);
    dialog.showModal();
  }
}

export const loadingView = (words: Words) => h("div", { class: "h-spinner", role: "progressbar", "aria-label": words.loading });

export const failureView = (message: string, words: Words, retry: () => void) =>
  h("div", { class: "h-empty", role: "alert" },
    h("h2", {}, words.loadFailed),
    h("p", { class: "h-muted" }, message),
    h("button", { type: "button", class: "h-button h-primary", onclick: retry }, words.retry));
