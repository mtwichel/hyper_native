import type { HyperElement } from "../core/element.ts";
import type { Screen } from "../core/navigation.ts";
import { h, setAttribute } from "./dom.ts";
import { inlineComponent } from "./inline.ts";
import { holdsControl, nameOf } from "./nested.ts";
import { Node, type Component, type Context, type Drawn } from "./registry.ts";
import { drawn, keyed, type Keyed } from "./slot.ts";

interface FillOptions {
  areRows?: boolean;
  /** Keeps elements with the same key apart when they are in different containers. */
  prefix?: string;
  /** Draws parts too. */
  hasParts?: boolean;
  /** Draws what can be inside a `text`. */
  isInline?: boolean;
}

/** Everything drawn inside one component. Ids keep the state of what is drawn across swaps. */
export class Children {
  private views = new Map<string, { view: View; container: HTMLElement }>();
  private used?: Set<string>;

  constructor(private context: Context, private screen: Screen) {}

  /** Runs `draw`, which calls `fill`, and removes whatever it no longer mentions. */
  pass(draw: () => void) {
    const used = (this.used = new Set());
    draw();
    this.used = undefined;
    for (const [key, { view }] of this.views) {
      if (used.has(key)) continue;
      this.views.delete(key);
      view.remove();
    }
  }

  fill(container: HTMLElement, elements: readonly HyperElement[], options: FillOptions = {}) {
    this.fillKeyed(container, keyed(elements, options.hasParts), options);
  }

  fillKeyed(container: HTMLElement, elements: readonly Keyed[], { areRows = false, prefix = "", isInline = false }: FillOptions = {}) {
    const wanted = new Map(elements.map(([key, element]) => [prefix + key, element]));
    // First, so that the ones that stay don't have to move, which would end their animations.
    for (const [key, { view, container: current }] of this.views) {
      if (current === container && !wanted.has(key)) view.outer.remove();
    }
    let index = 0;
    for (const [key, element] of wanted) {
      this.used?.add(key);
      let view = this.views.get(key)?.view;
      if (view) view.set(element);
      else view = new View(this.context, this.screen, element, areRows, isInline);
      this.views.set(key, { view, container });
      const there = container.children[index++];
      if (there !== view.outer) container.insertBefore(view.outer, there ?? null);
    }
  }

  /** Shows what changed without the server: running requests, and what the user entered. */
  refresh() {
    for (const { view } of this.views.values()) view.set(view.element);
  }

  remove() {
    this.pass(() => {});
  }
}

type WrapperKind = "" | "a" | "div" | "split a" | "split button";

/** One element on the page. */
class View {
  /** The outermost HTML element. Another one may take its place after `set`. */
  outer: Element;
  private inner!: Element;
  private node: Node;
  private drawn!: Drawn;
  private wrapper?: HTMLElement;
  private wrapperKind: WrapperKind = "";
  /** What takes the taps: the wrapper, or with controls inside, what lies behind them. */
  private tap?: HTMLElement;
  private children: Children;
  private actions?: { bar: HTMLElement; children: Children };
  private wasBusy = false;
  private wasSelected = false;
  private oldValue?: string;
  private oldFile?: File;
  private oldProgress?: number;
  private oldWords = "";
  /** The parts of the page that are off only because the element is. */
  private turnedOff: Switchable[] = [];
  private triggered?: number;
  private timer?: ReturnType<typeof setTimeout>;
  private observer?: IntersectionObserver;

  constructor(private context: Context, private screen: Screen, element: HyperElement, private isRow: boolean, private isInline: boolean) {
    this.children = new Children(context, screen);
    this.node = new Node(element, screen, context, isRow, this.children);
    this.remember();
    this.draw();
    this.outer = this.inner;
    if (isRow) {
      this.outer = h("li", { class: "h-row" }, this.inner);
      this.updateActions();
    }
    this.schedule();
  }

  get element() {
    return this.node.element;
  }

  set(element: HyperElement) {
    const isSame = element === this.element && this.node.isBusy === this.wasBusy && this.node.isSelected === this.wasSelected && this.value === this.oldValue
      && this.node.file === this.oldFile && this.node.progress === this.oldProgress && this.context.wordsKey === this.oldWords;
    if (isSame) {
      this.children.refresh();
      this.actions?.children.refresh();
      return;
    }
    const isSameStyle = element.get("style") === this.element.get("style");
    this.node.element = element;
    this.remember();
    for (const part of this.turnedOff) part.disabled = false;
    const { update } = this.drawn;
    if (update && isSameStyle && this.neededWrapper === this.wrapperKind) {
      this.children.pass(() => update(this.node));
      this.updateWrapper();
      this.updateDisabled();
    } else {
      const old = this.inner;
      const focused = old.contains(document.activeElement) ? (document.activeElement as HTMLElement) : undefined;
      this.drawn.remove?.();
      this.draw();
      if (old !== this.inner) {
        old.replaceWith(this.inner);
        if (this.outer === old) this.outer = this.inner;
        // A control inside may still be there.
        if (focused) (this.inner.contains(focused) ? focused : this.inner.matches(focusable) ? (this.inner as HTMLElement) : this.inner.querySelector<HTMLElement>(focusable))?.focus();
      }
    }
    if (this.isRow) this.updateActions();
    this.schedule();
  }

  remove() {
    clearTimeout(this.timer);
    this.observer?.disconnect();
    this.outer.remove();
    this.children.remove();
    this.actions?.children.remove();
    this.drawn.remove?.();
  }

  private get value() {
    return this.context.registry.inputs.has(this.element.tag) ? this.node.value : undefined;
  }
  private remember() {
    this.wasBusy = this.node.isBusy;
    this.wasSelected = this.node.isSelected;
    this.oldValue = this.value;
    this.oldFile = this.node.file;
    this.oldProgress = this.node.progress;
    this.oldWords = this.context.wordsKey;
  }

  // Drawing

  private draw() {
    const draw = this.component?.draw ?? drawUnknown;
    this.children.pass(() => {
      const result = draw(this.node);
      this.drawn = "element" in result ? result : { element: result };
    });
    const kind = this.neededWrapper;
    if (kind !== this.wrapperKind) {
      this.wrapperKind = kind;
      this.tap = kind ? this.makeTap(kind) : undefined;
      this.wrapper = kind.startsWith("split") ? h("div", { class: "h-split" }) : this.tap;
    }
    if (this.wrapper === this.tap) this.wrapper?.replaceChildren(this.drawn.element);
    else this.wrapper?.replaceChildren(this.tap!, this.drawn.element);
    this.updateWrapper();
    this.inner = this.wrapper ?? this.drawn.element;
    setAttribute(this.inner, "data-control", kind !== "" || (!this.isInline && this.component?.handlesTaps));
    this.updateDisabled();
  }

  private get component() {
    return this.isInline ? inlineComponent(this.element.tag) : this.context.registry.lookUp(this.element.tag);
  }

  /** A link, so that it opens in a new tab too, if it leads to a screen or a page. */
  private get neededWrapper(): WrapperKind {
    if (!this.component || this.component.handlesTaps || !this.element.isTappable) return "";
    // A link or button can't hold another one.
    if (holdsControl(this.element, this.context.registry)) return this.link ? "split a" : "split button";
    return this.link ? "a" : "div";
  }
  private get link(): URL | undefined {
    const { request, open, close, isDisabled } = this.element;
    if (isDisabled || close || this.element.isHandedOver || this.element.isSignIn || this.element.get("submit") !== undefined || request?.method !== "GET") return;
    if (open === "browser") return this.context.app.external(request.address, this.screen.url);
    if (open === "replace" || (!open && this.element.get("target") !== undefined)) return;
    return this.context.app.resolve(request.address, this.screen.url);
  }

  private makeTap(kind: WrapperKind) {
    if (kind.startsWith("split")) {
      return h(kind === "split a" ? "a" : "button", {
        class: "h-behind", type: kind === "split a" ? undefined : "button",
        onclick: (event: MouseEvent) => {
          if (kind === "split a" && (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey)) return;
          event.preventDefault();
          this.node.perform();
        },
      });
    }
    const isInside = (event: Event) => {
      const control = (event.target as Element).closest("a, button, input, select, textarea, label, [role=button]");
      return control !== this.wrapper;
    };
    return h(kind === "a" ? "a" : "div", {
      class: "h-tap",
      ...(kind === "div" ? { role: "button", tabindex: 0 } : {}),
      onclick: (event: MouseEvent) => {
        if (event.defaultPrevented || isInside(event)) return;
        if (kind === "a" && (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey)) return;
        event.preventDefault();
        this.node.perform();
      },
      onkeydown: (event: KeyboardEvent) => {
        if (kind === "a" || event.target !== this.wrapper || (event.key !== "Enter" && event.key !== " ")) return;
        event.preventDefault();
        if (!event.repeat) this.node.perform();
      },
    });
  }

  private updateWrapper() {
    if (!this.tap) return;
    setAttribute(this.tap, "href", this.link?.href);
    setAttribute(this.tap, "aria-busy", this.node.isBusy && "true");
    const { isSelected, isSelectable } = this.node;
    if (this.tap.localName === "a") setAttribute(this.tap, "aria-current", isSelected && "true");
    else setAttribute(this.tap, "aria-pressed", isSelectable && String(isSelected));
    if (this.tap !== this.wrapper) setAttribute(this.tap, "aria-label", nameOf(this.element, this.drawn.element));
  }

  /** Turns off everything the user can reach in it, but not the controls inside that are elements of their own. */
  private updateDisabled() {
    const { inner, tap } = this;
    const isControl = inner.hasAttribute("data-control");
    const isOff = this.node.isDisabled && isControl;
    const found = isOff ? [inner, ...inner.querySelectorAll("button, input, select, textarea")] : [];
    this.turnedOff = found.filter((each): each is Switchable =>
      "disabled" in each && !each.disabled && each.closest("[data-control]") === inner);
    for (const part of this.turnedOff) part.disabled = true;
    if (tap?.getAttribute("role") === "button") setAttribute(tap, "tabindex", isOff ? undefined : 0);
    if (!isControl) return;
    inner.classList.toggle("h-disabled", isOff);
    setAttribute(inner, "aria-disabled", isOff && !("disabled" in inner) && tap === this.wrapper && "true");
  }

  /** On a touch screen, swiping reveals these. With a mouse they are always there. */
  private updateActions() {
    const buttons = this.element.children.filter((child) => child.tag === "swipe-actions").flatMap((group) => drawn(group.children));
    if (!buttons.length) {
      this.actions?.children.remove();
      this.actions?.bar.remove();
      this.actions = undefined;
      return;
    }
    this.actions ??= { bar: h("div", { class: "h-actions" }), children: new Children(this.context, this.screen) };
    const { bar, children } = this.actions;
    children.pass(() => children.fill(bar, buttons));
    if (!bar.parentNode) this.outer.append(bar);
  }

  // Triggers

  private schedule() {
    const { element, screen } = this;
    const { trigger } = element;
    if (trigger === "appear" && !screen.appeared.has(element.uid)) {
      // Also when only the HTML element is new, since the old one can no longer appear.
      this.observer?.disconnect();
      if (typeof IntersectionObserver === "undefined") return void this.context.app.appear(element, screen);
      this.observer = new IntersectionObserver((entries, observer) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        observer.disconnect();
        void this.context.app.appear(element, screen);
      });
      this.observer.observe(this.outer);
    }
    if (this.triggered === element.uid) return;
    this.triggered = element.uid;
    clearTimeout(this.timer);
    if (typeof trigger === "number") this.poll(trigger, element.uid);
  }

  private poll(every: number, uid: number) {
    this.timer = setTimeout(async () => {
      if (!document.hidden) await this.context.app.poll(this.element, this.screen);
      // A new element has a timer of its own by now.
      if (this.element.uid === uid && this.outer.isConnected) this.poll(every, uid);
    }, every);
  }
}

type Switchable = Element & { disabled: boolean };

const focusable = "a[href], button, input, select, textarea, [tabindex]";

/** An old app will meet a newer server. */
const drawUnknown: Component = (node) => {
  const { tag, children } = node.element;
  const fallback = children.find((child) => child.tag === "fallback");
  const element = h("div", { class: `h-fallback${node.isRow ? " h-pad" : ""}` });
  if (fallback) node.fill(element, fallback.children);
  else if (node.context.isDebug) element.append(h("code", { class: "h-unknown" }, `Unknown component <${tag}>`));
  else element.hidden = true;
  return element;
};
