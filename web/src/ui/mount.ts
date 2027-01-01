import { HyperApp, type BearerToken, type PushToken } from "../core/app.ts";
import type { HyperEvent } from "../core/events.ts";
import type { AppTab, Layer, Screen } from "../core/navigation.ts";
import { fetchTransport, type Transport } from "../core/transport.ts";
import { wordsKey, type OwnWords } from "../core/words.ts";
import type { HyperController } from "./controller.ts";
import { h, setAttribute, setText } from "./dom.ts";
import { avoidEdgesOnce } from "./edges.ts";
import { openExternally } from "./external.ts";
import { BrowserHistory } from "./history.ts";
import { avoidKeyboard } from "./keyboard.ts";
import { locate } from "./locate.ts";
import type { Context, Registry } from "./registry.ts";
import { failureView, loadingView, ScreenView } from "./screen.ts";
import { copy, share } from "./share.ts";
import { drawn } from "./slot.ts";
import { shrink } from "./shrink.ts";
import { Signals } from "./signals.ts";
import { SignInRedirect } from "./sign-in.ts";
import { PageColors } from "./theme.ts";
import { Toast } from "./toast.ts";
import { Children } from "./view.ts";

export interface MountOptions {
  registry: Registry;
  /** Where the server answers with the `<app>`. By default, the root of this page's own server. */
  url?: string | URL;
  /** The page's own version and build, which the server gets with every request. */
  version?: string;
  build?: string;
  /**
   * What the client itself says, such as "Try again", in the user's language. What is left out is English.
   * Pass a function if the words can change while the app runs. It is asked whenever one is needed.
   */
  words?: OwnWords;
  /** For signing in with a library such as Firebase or Supabase. Cookies need nothing. */
  token?: BearerToken;
  /**
   * What `open="browser"` may open besides `http` and `https`, such as `["mailto", "webcal"]`. Never
   * `javascript` and others that run code.
   */
  schemes?: readonly string[];
  /** For notifications. Returns this browser's token, and may ask for permission only when `mayAsk` is true. */
  push?: PushToken;
  /** For opening links from the page around the app. */
  controller?: HyperController;
  /** Told when a screen shows, a control is used and a request fails, for the page's own analytics. Values of forms are never in it. */
  onEvent?: (event: HyperEvent) => void;
  /** Replaces `fetch`. */
  transport?: Transport;
  /** Whether to show unknown components and protocol errors. By default, only on localhost. */
  isDebug?: boolean;
}

/** Shows a whole app in `host`, which should fill the page. Returns a function that ends it. */
export function mount(host: HTMLElement, options: MountOptions): () => void {
  const { registry, token, transport = fetchTransport } = options;
  const isDebug = options.isDebug ?? /^(localhost|127\.0\.0\.1|\[::1\])$|\.localhost$/.test(location.hostname);
  const home = new URL(options.url ?? "/", location.href);
  const storageKey = `hyper ${home}`;
  const themeKey = `hyper theme ${home}`;
  // Storage can be full, or turned off.
  const themeStorage = {
    read: () => {
      try {
        return localStorage.getItem(themeKey);
      } catch {
        return null;
      }
    },
    write: (markup: string | undefined) => {
      try {
        if (markup === undefined) localStorage.removeItem(themeKey);
        else localStorage.setItem(themeKey, markup);
      } catch {}
    },
  };
  const colors = new PageColors();
  const signals = new Signals(registry.sounds);
  let isScheduled = false;
  const app: HyperApp = new HyperApp({
    home, transport, token, push: options.push, onEvent: options.onEvent, themeStorage, isDebug, version: options.version, build: options.build,
    inputs: registry.inputs, catalogs: registry.catalogs, isKnown: (tag) => registry.lookUp(tag) !== undefined,
    schemes: options.schemes, words: options.words, openExternally: (url) => openExternally(url, () => app.words), share, copy, shrink, signIn: (url) => redirect.run(url, save),
    signal: (signal) => signals.give(signal), locate,
    onChange: () => {
      // One response can change a lot. The user sees only the end of it.
      if (isScheduled) return;
      isScheduled = true;
      queueMicrotask(() => {
        isScheduled = false;
        if (isStopped) return;
        colors.update(app.theme);
        view.update();
        for (const watch of watchers) watch();
        browser.sync();
      });
    },
  });
  let isStopped = false;
  const watchers = new Set<() => void>();
  const view = new AppView(host, { app, registry, isDebug, wordsKey: "", watchers });
  const isReturning = BrowserHistory.isReturning;
  const save = () => {
    const saved = app.save();
    // Storage can be full, or turned off.
    try {
      if (saved) sessionStorage.setItem(storageKey, saved);
    } catch {}
  };
  const load = () => {
    try {
      return sessionStorage.getItem(storageKey);
    } catch {
      return null;
    }
  };
  const redirect = new SignInRedirect(load(), isReturning);
  const browser = new BrowserHistory(app);
  let leftAt: number | undefined;
  const onVisibility = () => {
    if (document.hidden) {
      leftAt = Date.now();
      save();
    } else if (leftAt !== undefined) {
      void app.comeBack(Date.now() - leftAt);
      // Something may have become due meanwhile.
      view.update();
      leftAt = undefined;
    }
  };
  document.addEventListener("visibilitychange", onVisibility);
  addEventListener("pagehide", save);
  // The browser asks, in its own words.
  const onLeave = (event: Event) => app.isGuarded && event.preventDefault();
  addEventListener("beforeunload", onLeave);

  const link = new URL(location.href);
  link.hash = "";
  void app.start(isReturning || redirect.hasReturned ? { restoring: load() } : { link });
  // Before the first frame, so that the page doesn't flash the app's own colors.
  colors.update(app.theme);
  options.controller?.attach(app);

  return () => {
    isStopped = true;
    options.controller?.attach(undefined);
    document.removeEventListener("visibilitychange", onVisibility);
    removeEventListener("pagehide", save);
    removeEventListener("beforeunload", onLeave);
    browser.stop();
    app.stop();
    view.remove();
    colors.remove();
    signals.stop();
  };
}

/** The tabs, every screen, and the sheets on top of them. */
class AppView {
  private tabBar = h("nav", { class: "h-tabs" });
  private stage = h("main", { class: "h-stage" });
  private accessory = h("aside", { class: "h-accessory", hidden: true });
  private accessoryView?: { screen: Screen; children: Children };
  private status = h("div", { class: "h-status" });
  private root: HTMLElement;
  private tabs = new Map<AppTab, HTMLElement>();
  private layers = new Map<Layer, LayerView>();
  private dialogs = new Map<Layer, HTMLDialogElement>();
  private toast = new Toast();
  private pageTitle = document.title;
  private shown?: Screen;
  private shownStatus?: string;
  private stopAvoiding: (() => void)[];

  constructor(private host: HTMLElement, private context: Context) {
    this.root = h("div", { class: "h-app" }, this.tabBar,
      h("div", { class: "h-pane" }, this.stage, this.accessory), this.status);
    host.append(this.root);
    this.status.append(loadingView(context.app.words));
    this.stopAvoiding = [avoidKeyboard(this.root), avoidEdgesOnce(this.root)];
  }

  update() {
    const { app } = this.context;
    const base = app.baseLayer;
    const { words } = app;
    this.context.wordsKey = wordsKey(words);
    const failure = app.shellError?.();
    const status = base ? "" : `${failure ?? "loading"} ${this.context.wordsKey}`;
    if (this.shownStatus !== status) {
      this.shownStatus = status;
      this.status.replaceChildren(...(!status ? [] : [failure ? failureView(failure, words, () => void app.start()) : loadingView(words)]));
    }
    this.updateTabs();
    this.updateAccessory();

    const bases = app.single ? [app.single] : app.tabs.map((tab) => tab.layer);
    const live = new Set(bases.flatMap((layer) => layer.stack));
    const visible = new Set(base?.stack);
    for (const [layer, view] of this.layers) {
      if (!live.has(layer)) {
        this.layers.delete(layer);
        view.remove();
      }
      const dialog = this.dialogs.get(layer);
      if (dialog && !visible.has(layer)) {
        this.dialogs.delete(layer);
        dialog.close();
        dialog.remove();
      }
    }
    // A tab that nobody has opened has nothing to show.
    for (const layer of visible) if (!this.layers.has(layer)) this.layers.set(layer, new LayerView(this.context, layer));
    for (const [layer, view] of this.layers) {
      view.update();
      if (layer.parent) continue;
      if (view.element.parentNode !== this.stage) this.stage.append(view.element);
      setAttribute(view.element, "inert", layer !== base);
    }
    for (const layer of visible) if (layer.parent && !this.dialogs.has(layer)) this.present(layer);

    const screen = app.visibleScreen;
    const top = base?.top;
    const bottom = (screen && top && this.layers.get(top)?.screens.get(screen)?.bottomHeight) ?? 0;
    this.toast.update(app.message, (top && this.dialogs.get(top)) ?? this.stage, bottom);
    document.title = [screen?.title, this.pageTitle].filter(Boolean).join(" – ");
    if (screen && this.shown && screen !== this.shown) this.moveFocus(screen);
    this.shown = screen;
  }

  remove() {
    for (const stop of this.stopAvoiding) stop();
    this.toast.remove();
    this.accessoryView?.children.remove();
    for (const dialog of this.dialogs.values()) dialog.close();
    for (const view of this.layers.values()) view.remove();
    this.root.remove();
    document.title = this.pageTitle;
  }

  /** Keyboards and screen readers start at the new screen, not at the top of the page. */
  private moveFocus(screen: Screen) {
    const focused = document.activeElement;
    const view = [...this.layers.values()].map((layer) => layer.screens.get(screen)).find(Boolean);
    if (view && (!focused || focused === document.body || focused.closest("[inert]"))) view.focus();
  }

  private updateTabs() {
    const { app, registry } = this.context;
    this.tabBar.hidden = app.tabs.length < 2;
    for (const [tab, link] of this.tabs) {
      if (app.tabs.includes(tab)) continue;
      link.remove();
      this.tabs.delete(tab);
    }
    for (const tab of app.tabs) {
      let link = this.tabs.get(tab);
      if (!link) {
        link = h("a", {
          class: "h-tab", href: tab.url.href,
          onclick: (event: MouseEvent) => {
            if (event.metaKey || event.ctrlKey || event.shiftKey) return;
            event.preventDefault();
            // Choosing the current tab goes back to its start.
            void (tab.id === app.selectedTab ? app.setPath([], tab.layer) : app.select(tab.id));
          },
        });
        this.tabs.set(tab, link);
        this.tabBar.append(link);
      }
      setAttribute(link, "aria-current", tab.id === app.selectedTab && "page");
      const { element } = tab;
      const shows = JSON.stringify(element.attributes);
      if (link.dataset.shows === shows) continue;
      link.dataset.shows = shows;
      const badge = element.get("badge");
      link.replaceChildren(
        h("span", { class: "h-tab-icon" }, registry.iconNamed(element.get("icon") ?? ""), badge && h("span", { class: "h-count" }, badge)),
        h("span", {}, element.get("title") ?? ""),
      );
    }
  }

  private updateAccessory() {
    const screen = this.context.app.accessory;
    if (screen !== this.accessoryView?.screen) {
      this.accessoryView?.children.remove();
      this.accessoryView = screen && { screen, children: new Children(this.context, screen) };
    }
    const elements = screen?.content?.children ?? [];
    const children = this.accessoryView?.children;
    children?.pass(() => children.fill(this.accessory, elements));
    this.accessory.hidden = !drawn(elements).length;
  }

  private present(layer: Layer) {
    const { app } = this.context;
    const dismiss = () => void app.dismiss(layer.parent!);
    let isOutside = false;
    const dialog: HTMLDialogElement = h("dialog", {
      class: `h-${layer.style}`, "aria-label": layer.root.title || undefined,
      // The Escape key, or Android's back button.
      oncancel: (event: Event) => {
        if (event.target !== dialog) return;
        event.preventDefault();
        dismiss();
      },
      // Not when a drag that selects text ends outside.
      onpointerdown: (event: Event) => (isOutside = event.target === dialog),
      onclick: (event: Event) => isOutside && event.target === dialog && dismiss(),
    }, this.layers.get(layer)!.element);
    this.dialogs.set(layer, dialog);
    this.root.append(dialog);
    dialog.showModal();
  }
}

/** One stack of screens. Those underneath keep their place. */
class LayerView {
  readonly element = h("div", { class: "h-layer" });
  readonly screens = new Map<Screen, ScreenView>();

  constructor(private context: Context, private layer: Layer) {
    this.update();
  }

  update() {
    const live = this.layer.screens;
    for (const [screen, view] of this.screens) {
      if (live.includes(screen)) continue;
      this.screens.delete(screen);
      view.remove();
    }
    const isFirst = this.screens.size === 0;
    for (const [index, screen] of live.entries()) {
      let view = this.screens.get(screen);
      if (view) view.update();
      else {
        view = new ScreenView(this.context, screen, this.layer);
        this.screens.set(screen, view);
        if (!isFirst && index === live.length - 1) view.element.classList.add("h-entering");
      }
      if (this.element.children[index] !== view.element) this.element.insertBefore(view.element, this.element.children[index] ?? null);
      setAttribute(view.element, "inert", index < live.length - 1);
    }
  }

  remove() {
    for (const view of this.screens.values()) view.remove();
    this.element.remove();
  }
}
