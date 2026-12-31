import { CookieJar } from "./cookies.ts";
import { parse, swapOf, targetOf, TestElement, type Query } from "./element.ts";

export { TestElement, type Query } from "./element.ts";

const mimeType = "application/vnd.hyper+xml";
const methods = ["get", "post", "put", "patch", "delete"];

export interface TestOptions {
  /** Where the app thinks that it runs. `https://app.test` by default. */
  origin?: string;
  /** Sent with every request, such as `Authorization`, or `Hyper-Client` for another device. */
  headers?: Record<string, string>;
  /** Cookies to begin with. */
  cookies?: Record<string, string>;
  /** The tags of the app's own inputs, and what each holds when the markup has no `value`. */
  inputs?: Record<string, string>;
}

/** What a user puts in an input: a text, a number, on or off, several choices, or a file. Undefined takes a file away. */
export type Entry = string | number | boolean | string[] | File | undefined;

type OpenStyle = "push" | "sheet" | "cover" | "replace";
type Scope = "screen" | "sheet" | "root";

/** A question that has to be answered before anything else. */
export interface Question {
  title: string;
  message?: string;
  /** The name of the button that goes ahead. */
  button: string;
}

interface Answer {
  status: number;
  headers: Headers;
  url: URL;
  /** Undefined if there is no markup. */
  root?: TestElement;
  /** For errors, such as `POST /orders answered 422`. */
  name: string;
}

/** One live screen. */
class Screen {
  url: URL;
  content?: TestElement;
  groups = new Set<string>();
  isStale = false;
  isLinked = false;
  /** What the user entered, by the `uid` of the input. */
  drafts = new Map<number, string>();
  files = new Map<number, File>();
  /** What the inputs held when they were loaded or last sent, by key. */
  saved = new Map<string, string>();

  constructor(url: URL) {
    this.url = url;
  }
}

/** A stack of screens, and the sheet over it. */
class Layer {
  screens: Screen[];
  style: "base" | "sheet" | "cover";
  parent?: Layer;
  presented?: Layer;

  constructor(root: Screen, style: Layer["style"] = "base", parent?: Layer) {
    this.screens = [root];
    this.style = style;
    this.parent = parent;
  }

  get stack(): Layer[] {
    return [this, ...(this.presented?.stack ?? [])];
  }
}

interface Field {
  element: TestElement;
  name: string;
  /** The same after the server sends the form again. */
  key: string;
}

/**
 * Uses an app as a person would, without a device or a port, for tests. It follows the protocol's rules for
 * what an answer does. Each one has cookies of its own, so two of them are two people.
 *
 * What a user would only see as "Something went wrong" is an error here.
 */
export class TestClient {
  /** Can be changed at any time. */
  headers: Record<string, string>;
  /** The latest brief message, from `Nav-Message`, since the user last did something. */
  message?: { text: string; tone?: string };
  /** What waits for `confirm` or `cancel`. */
  question?: Question;
  /** The last thing that was handed to the system, and not to the server. */
  outside?: { kind: "browser" | "auth" | "share" | "copy" | "push"; value: string };
  /** The status of the latest answer. */
  status = 0;
  /** The selected tab. Empty in an app without tabs. */
  tab = "";

  private app: { fetch(request: Request): Response | Promise<Response> };
  private home: URL;
  private jar = new CookieJar();
  private inputs: Map<string, string>;
  private single?: Layer;
  private tabs: { element: TestElement; url: URL; layer: Layer }[] = [];
  private link?: { url: URL; isRefused: boolean };
  private goAhead?: () => Promise<void>;
  private signIn?: { callback: string; state: string };
  /** Whether a new shell is loading its first screen, which may not answer with another shell. */
  private isReplaced = false;

  constructor(app: { fetch(request: Request): Response | Promise<Response> }, options: TestOptions = {}) {
    this.app = app;
    this.home = new URL("/", options.origin ?? "https://app.test");
    this.headers = { ...options.headers };
    this.jar.store(Object.entries(options.cookies ?? {}).map(([name, value]) => `${name}=${encodeURIComponent(value)}`), this.home);
    this.inputs = new Map(Object.entries({
      search: "", hidden: "", "text-field": "", "text-area": "", "date-field": "", "file-field": "", toggle: "false", picker: "",
      "multi-picker": "", stepper: "0", ...options.inputs,
    }));
  }

  // What is there

  /** The visible screen. */
  get screen(): TestElement {
    const { content, url } = this.visible;
    if (!content) throw new Error(`${pathOf(url)} has not loaded.`);
    return content;
  }

  /** The addresses of what is open in this tab, from the bottom up, such as `["/items", "sheet /items/new"]`. */
  get places(): string[] {
    return this.base.stack.flatMap(({ style, screens }) =>
      screens.map(({ url }, i) => (i === 0 && style !== "base" ? `${style} ${pathOf(url)}` : pathOf(url))));
  }

  get cookies(): Record<string, string> {
    return Object.fromEntries(this.jar.for(this.home).reverse());
  }

  /** The one element that fits, on the visible screen. A tab is `#tab-` and its id. Throws if there is none, or more than one. */
  find(query: Query): TestElement {
    return this.tabFor(query)?.element ?? this.screen.find(query);
  }
  findAll(query: Query) {
    return this.screen.findAll(query);
  }
  has(query: Query) {
    return !!this.tabFor(query) || this.screen.has(query);
  }

  /** What an input holds: what the user entered, or else what the server sent. */
  value(input: Query | TestElement): string {
    return this.valueOf(this.inputFor(input).element, this.visible);
  }

  // What the user does

  /**
   * Opens the app, or the screen at an address as a link does. Opening `/` again is like closing the app and
   * coming back: it starts anew, with its cookies.
   */
  async open(address = "/") {
    this.begin();
    const url = this.resolve(address, this.home);
    if (!url) throw new Error(`Not an address of this app: ${address}`);
    url.hash = "";
    const isHome = pathOf(url) === "/";
    if (isHome || !this.layers.length) {
      this.link = isHome ? undefined : { url, isRefused: false };
      return this.start();
    }
    const place = this.placeOf(url);
    const closing = place?.isRoot ? place.layer.stack.flatMap(({ screens }) => screens).slice(1) : [];
    await this.askToLeave(closing, async () => {
      this.link = { url, isRefused: false };
      this.follow(url);
      this.visible.isStale = true;
      await this.settle();
    });
  }

  /** Taps a control or a tab. If it asks something first, `question` has that, and nothing is sent until `confirm`. */
  async tap(what: Query | TestElement) {
    this.begin();
    if (!(what instanceof TestElement)) {
      const isTab = !this.base.presented && !this.visible.content?.findAll(what).some(isTappable);
      const tab = this.tabFor(what) ?? (isTab ? this.tabs.find(({ element }) => element.get("title") === what) : undefined);
      if (tab) {
        if (this.base.presented) throw new Error(`${tab.element.name} is under a sheet.`);
        this.tab = tab.element.id!;
        return this.settle();
      }
    }
    const control = this.current(what, isTappable, "can be tapped");
    if (isDisabled(control)) throw new Error(`${control.name} is disabled.`);
    await this.ask(control, this.visible);
  }

  /** Runs a control that does so by itself: with `trigger="appear"`, or one round of `every 5s`. */
  async run(what: Query | TestElement) {
    this.begin();
    const control = this.current(what, (element) => !!requestOf(element), "has a request");
    if (isDisabled(control)) throw new Error(`${control.name} is disabled.`);
    await this.perform(control, this.visible);
  }

  /** Enters something in an input. If that sends a request, such as in a `<search>`, waits for the answer. */
  async fill(input: Query | TestElement, entry: Entry) {
    this.begin();
    const screen = this.visible;
    const { element, key } = this.inputFor(input);
    if (isDisabled(element)) throw new Error(`${element.name} is disabled.`);
    if (element.tag === "hidden") throw new Error(`${element.name} is hidden, so a user can't fill it in.`);
    if ((element.tag === "file-field") !== (entry === undefined || entry instanceof File)) {
      throw new Error(`${element.name} takes ${element.tag === "file-field" ? "a File" : "a value"}.`);
    }
    if (element.tag === "file-field") {
      const file = entry as File | undefined;
      const limit = Number(element.get("max-size") ?? Infinity);
      if (file && file.size > limit) throw new Error(`${element.name} takes at most ${limit} bytes.`);
      if (file) screen.files.set(element.uid, file);
      else screen.files.delete(element.uid);
      screen.drafts.set(element.uid, file?.name ?? element.get("value") ?? "");
    } else screen.drafts.set(element.uid, entered(element, entry as Exclude<Entry, File | undefined>));

    const { trigger } = element.attributes;
    const form = this.formAround(element, screen);
    if (requestOf(element) && (trigger === undefined || trigger === "change")) await this.perform(element, screen, true);
    if (!form || !requestOf(form) || isDisabled(form) || form.get("trigger") !== "change") return;
    const same = screen.content?.first((each) => each.tag === "form" && (each.uid === form.uid || keyOf(each) === keyOf(form)));
    if (same && this.fields(same).some((field) => field.key === key)) await this.perform(same, screen, true);
  }

  /** Submits a form, as its button does. Without one named, the only form on the screen. */
  async submit(what: Query | TestElement = { tag: "form" }) {
    this.begin();
    const screen = this.visible;
    const form = this.current(what, ({ tag }) => tag === "form", "is a form");
    if (isDisabled(form)) throw new Error(`${form.name} is disabled.`);
    const button = screen.content!.first((each) => {
      const id = each.get("submit");
      return id !== undefined && !requestOf(each) && !isDisabled(each) && this.formFor(id, each, screen)?.uid === form.uid;
    });
    await (button ? this.ask(button, screen) : this.perform(form, screen));
  }

  /** Goes ahead with what `question` asks. */
  async confirm() {
    const go = this.goAhead;
    if (!go) throw new Error("There is no question to confirm.");
    this.cancel();
    this.message = undefined;
    await go();
  }

  cancel() {
    this.question = undefined;
    this.goAhead = undefined;
  }

  /** Goes back: closes the visible screen, or its sheet. */
  async back() {
    this.begin();
    const layer = this.base.stack.at(-1)!;
    const closing = layer.screens.at(-1)!;
    if (layer.screens.length === 1 && !layer.parent) throw new Error("There is nothing to go back to.");
    await this.askToLeave([closing], () => {
      if (layer.screens.length > 1) layer.screens.pop();
      else layer.parent!.presented = undefined;
      return this.settle();
    });
  }

  /** Comes back from the page of an `open="auth"`, with the query that it was given, such as `code=1&state=2`. */
  async comeBack(query: string) {
    this.begin();
    const signIn = this.signIn;
    if (!signIn) throw new Error("No page for signing in is open.");
    this.signIn = undefined;
    const given = new URLSearchParams(query);
    if (query !== "cancelled=true" && given.get("state") !== signIn.state) throw new Error("A client refuses this `state`, which is not the one it left with.");
    const url = this.resolve(signIn.callback, this.home)!;
    url.search += (url.search ? "&" : "?") + query;
    // A GET only because the way back is one. It changes things like a form.
    await this.apply(await this.send("GET", url, "fragment"), "POST", new TestElement("sign-in", {}, []), this.visible);
  }

  // Finding things

  private get layers() {
    return this.single ? [this.single] : this.tabs.map(({ layer }) => layer);
  }
  private get base(): Layer {
    const base = this.single ?? this.tabs.find(({ element }) => element.id === this.tab)?.layer;
    if (!base) throw new Error("The app is not open. Call `open()` first.");
    return base;
  }
  private get visible(): Screen {
    return this.base.stack.at(-1)!.screens.at(-1)!;
  }
  private get live() {
    return this.layers.flatMap((layer) => layer.stack).flatMap(({ screens }) => screens);
  }
  private layerOf(screen: Screen) {
    return this.layers.flatMap((layer) => layer.stack).find(({ screens }) => screens.includes(screen));
  }

  private tabFor(query: Query) {
    if (typeof query !== "string" || !query.startsWith("#tab-") || this.screenHas(query)) return;
    return this.tabs.find(({ element }) => `#tab-${element.id}` === query);
  }
  private screenHas(query: Query) {
    return !!this.layers.length && !!this.visible.content?.has(query);
  }

  private begin() {
    if (this.question) throw new Error(`The app asks ${JSON.stringify(this.question.title)}. Call confirm() or cancel() first.`);
    this.message = undefined;
  }

  /** The element that is meant, among those that `fits` takes. */
  private current(what: Query | TestElement, fits: (element: TestElement) => boolean, need: string): TestElement {
    const { screen } = this;
    if (what instanceof TestElement) {
      const same = screen.first(({ uid }) => uid === what.uid);
      if (!same) throw new Error(`${what.name} is no longer on ${pathOf(this.visible.url)}. Find it again.`);
      if (!fits(same)) throw new Error(`${same.name} is not something that ${need}.`);
      return same;
    }
    const found = screen.findAll(what);
    const fitting = found.filter(fits);
    if (fitting.length === 1) return fitting[0];
    if (found.length && !fitting.length) throw new Error(`${found.map(({ name }) => name).join(", ")} is not something that ${need}.`);
    return screen.find(what);
  }

  private inputFor(what: Query | TestElement): Field {
    const element = this.current(what, (each) => this.isInput(each), "takes a value");
    return this.fields(this.screen).find((field) => field.element.uid === element.uid)!;
  }

  // The shell

  private async start() {
    const answer = await this.send("GET", this.home, "app");
    const root = markupOf(answer);
    if (root.tag !== "app") throw new Error(`${answer.name} with <${root.tag}>, not an <app>.`);
    this.build(root, answer);
    await this.settle();
  }

  private build(shell: TestElement, { status, url: base }: Answer) {
    const href = this.resolve(shell.get("href"), base);
    this.single = href && new Layer(new Screen(href));
    this.tabs = shell.children.filter(({ tag }) => tag === "tab").map((element) => {
      const url = this.resolve(element.get("href"), base);
      if (!element.id || !url) throw new Error(`${element} needs an id, and an href on this server.`);
      return { element, url, layer: new Layer(new Screen(url)) };
    });
    if (new Set(this.tabs.map(({ element }) => element.id)).size < this.tabs.length) throw new Error(`Two tabs have one id: ${shell}`);
    if (!this.layers.length) throw new Error(`This <app> has no tabs and no href: ${shell}`);
    this.tab = this.single ? "" : this.tabs[0].element.id!;
    const start = this.resolve(shell.get("start"), base);
    if (this.link && (status < 400 || !this.link.isRefused)) this.follow(this.link.url);
    else if (start && !this.link) this.follow(start);
  }

  private async replace(shell: TestElement, answer: Answer) {
    this.build(shell, answer);
    this.isReplaced = true;
    try {
      await this.settle();
    } finally {
      this.isReplaced = false;
    }
  }

  /** Where a link opens, and whether that is the first screen there. */
  private placeOf(link: URL) {
    if (pathOf(link) === "/") return;
    const closeness = (url: URL) =>
      pathOf(url) === pathOf(link) ? Infinity : link.pathname.startsWith(url.pathname.replace(/\/?$/, "/")) ? url.pathname.length : 0;
    let best = this.tabs.find(({ element }) => element.id === this.tab);
    for (const tab of this.tabs) if (!best || closeness(tab.url) > closeness(best.url)) best = tab;
    const layer = this.single ?? best!.layer;
    return { tab: this.single ? undefined : best, layer, isRoot: pathOf(best?.url ?? layer.screens[0].url) === pathOf(link) };
  }

  private follow(link: URL) {
    const place = this.placeOf(link);
    if (!place) return (this.link = undefined);
    const { tab, layer, isRoot } = place;
    if (tab) this.tab = tab.element.id!;
    if (isRoot) {
      layer.screens = layer.screens.slice(0, 1);
      layer.presented = undefined;
      return;
    }
    const top = layer.stack.at(-1)!;
    if (pathOf(top.screens.at(-1)!.url) === pathOf(link)) return;
    const screen = new Screen(link);
    screen.isLinked = true;
    top.screens.push(screen);
  }

  // Screens

  /** Loads the visible screen if it never was, or if a change made it out of date. */
  private async settle() {
    const screen = this.visible;
    if (!screen.content || screen.isStale) await this.load(screen);
  }

  private async load(screen: Screen) {
    const isRefresh = !!screen.content;
    const isLink = !!this.link && pathOf(this.link.url) === pathOf(screen.url);
    const answer = await this.send("GET", screen.url, "screen");
    if (isLink && answer.status !== 401) this.link = undefined;
    const root = markupOf(answer);
    const isRefused = isLink && root.tag === "app" && answer.status === 401;
    if (isRefused) this.link = { url: screen.url, isRefused };
    if (root.tag === "app" && (isRefused || !this.isReplaced)) return this.replace(root, answer);
    if (root.tag !== "screen") throw new Error(`${answer.name} with <${root.tag}>, not a <screen>.`);
    screen.isStale = false;
    // What is there stays, as in every client.
    if (isRefresh && answer.status >= 400) return;
    screen.url = answer.url;
    if (screen.isLinked && !isRefresh) this.move(screen, root.get("tab"));
    this.display(root, screen, answer, true);
    const search = root.first(({ tag }) => tag === "search");
    if (search && screen.drafts.get(search.uid)) await this.perform(search, screen, true);
  }

  /** To the tab that the screen says it belongs to. */
  private move(screen: Screen, id: string | undefined) {
    const tab = this.tabs.find(({ element }) => element.id === id);
    const layer = this.layerOf(screen);
    if (!tab || !layer || tab.layer.stack.includes(layer)) return;
    layer.screens = layer.screens.filter((each) => each !== screen);
    tab.layer.stack.at(-1)!.screens.push(screen);
    this.tab = tab.element.id!;
  }

  /** A load keeps what the user has typed. An answer to a control has the last word. */
  private display(root: TestElement, screen: Screen, { headers }: Answer, isLoad: boolean) {
    const typed = new Map<string, string>();
    const files = this.filesOn(screen);
    if (isLoad && screen.content) {
      for (const { element, key } of this.fields(screen.content)) {
        const draft = screen.drafts.get(element.uid);
        if (draft !== undefined && !this.savesItself(element)) typed.set(key, draft);
      }
    }
    screen.content = root;
    screen.drafts = new Map();
    if (isLoad) screen.saved = new Map(this.fields(root).map(({ element, key }) => [key, this.initial(element)]));
    this.keep(typed, screen);
    screen.files = new Map();
    if (isLoad) this.keepFiles(files, screen);
    screen.groups = quotedList(headers.get("cache-groups"));
    screen.isStale = false;
  }

  // Running a control

  private async ask(control: TestElement, screen: Screen) {
    const { confirm, "confirm-title": title, "confirm-label": button = control.get("label") ?? "OK" } = control.attributes;
    const go = () => this.perform(control, screen);
    if (title ?? confirm) return this.wait(title ? { title, message: confirm, button } : { title: confirm, button }, go);
    const scope = control.tag !== "form" && requestOf(control) && control.get("submit") === undefined ? scopeOf(control.get("guard")) : undefined;
    const guard = scope && this.guardOf([screen, ...this.closedBy(scope, screen)]);
    if (guard) return this.wait({ title: guard, button: "Discard" }, go);
    const close = scopeOf(control.get("close"));
    if (close) return this.askToLeave(this.closedBy(close, screen), go);
    await go();
  }

  private wait(question: Question, go: () => Promise<void>) {
    this.question = question;
    this.goAhead = go;
  }

  private async askToLeave(closing: Screen[], go: () => Promise<void>) {
    const guard = this.guardOf(closing);
    if (guard) this.wait({ title: guard, button: "Discard" }, go);
    else await go();
  }

  /** The question of a form with changes that would be lost with these screens. */
  private guardOf(closing: Screen[]) {
    for (const screen of closing.toReversed()) {
      const form = screen.content?.first((each) => each.tag === "form" && !!each.get("guard") && this.fields(each).some(({ element, key }) =>
        screen.drafts.has(element.uid) && !this.savesItself(element) && this.valueOf(element, screen) !== (screen.saved.get(key) ?? this.initial(element))));
      if (form) return form.get("guard");
    }
  }

  /** `isChange` means that the user is still filling in the form. */
  private async perform(element: TestElement, screen: Screen, isChange = false): Promise<void> {
    const close = scopeOf(element.get("close"));
    if (close) {
      this.close(close, screen);
      return this.settle();
    }
    const shared = [element.get("share"), element.get("share-url")].filter((each) => each !== undefined).join("\n");
    if (shared) return void (this.outside = { kind: "share", value: shared });
    const copied = element.get("copy");
    if (copied !== undefined) return void (this.outside = { kind: "copy", value: copied });
    if (element.get("ask") === "push") return void (this.outside = { kind: "push", value: "" });

    let control = element;
    /** What has the values. */
    let source = element;
    const id = element.get("submit");
    if (id !== undefined || element.get("include") === "form") {
      const form = this.formFor(id ?? "", element, screen);
      if (!form) throw new Error(`${element.name} is for the form ${JSON.stringify(id ?? "around it")}, which is not on ${pathOf(screen.url)}.`);
      if (id !== undefined && isDisabled(form)) throw new Error(`${form.name} is disabled.`);
      source = form;
      if (id !== undefined && !requestOf(element)) control = form;
    }
    const request = requestOf(control);
    if (!request) throw new Error(`${control.name} has nothing to send.`);
    const { method, address } = request;
    const open = control.get("open");
    if (open === "auth") return this.leaveToSignIn(address, control.get("callback"), screen.url);
    if (open === "browser") return void (this.outside = { kind: "browser", value: new URL(address, screen.url).href });
    const url = this.resolve(address, screen.url);
    if (!url) throw new Error(`${control.name} leads to another server: ${address}`);

    const values = this.submitted(source, screen);
    if (method === "GET" && values.length) {
      url.hash = "";
      url.search += (url.search ? "&" : "?") + new URLSearchParams(values);
    }
    const style = styleOf(open);
    if (method === "GET" && (style || (control.get("target") === undefined && control.tag !== "option"))) {
      return this.load(this.make(style ?? "push", screen, url)!);
    }

    const sent = new Map(this.fields(source).map(({ element, key }) => [key, this.valueOf(element, screen)]));
    const body = method === "GET" ? undefined : await this.bodyOf(source, values, screen, isChange && source.tag === "form");
    const answer = body && "status" in body ? body : await this.send(method, url, "fragment", body);
    if (id !== undefined && method !== "GET" && answer.status < 400) for (const [key, value] of sent) screen.saved.set(key, value);
    await this.apply(answer, method, control, screen, isChange);
  }

  /** The values, or with files the parts. If the server refuses a file for a storage service, its answer to that. */
  private async bodyOf(source: TestElement, values: [string, string][], screen: Screen, isAsking: boolean) {
    const fields = isAsking ? [] : this.sentFrom(source).filter(({ element }) => element.tag === "file-field");
    if (!fields.length) return new URLSearchParams(values);
    const names = new Set(fields.map(({ name }) => name));
    const parts: [string, string | File][] = values.filter(([name]) => !names.has(name));
    for (const { element, name } of fields) {
      const file = screen.files.get(element.uid);
      if (!file) continue;
      const address = element.get("upload");
      if (address === undefined) {
        parts.push([name, file]);
        continue;
      }
      const about = new URLSearchParams({ name: file.name, type: file.type || "application/octet-stream", size: String(file.size) });
      const answer = await this.send("POST", this.resolve(address, screen.url)!, "upload", about);
      const root = markupOf(answer);
      if (root.tag !== "upload") return answer;
      // The storage service is not part of the app, so the file goes nowhere.
      parts.push([name, root.get("ref") ?? ""]);
    }
    if (fields.every(({ element }) => element.get("upload") !== undefined)) return new URLSearchParams(parts as [string, string][]);
    const data = new FormData();
    for (const [name, value] of parts) data.append(name, value);
    return data;
  }

  private async apply(answer: Answer, method: string, control: TestElement, screen: Screen, isChange = false) {
    const { status, headers, root, name } = answer;
    const isDone = status < 400;
    this.message = messageOf(headers.get("nav-message")) ?? this.message;
    if (root?.tag === "app") return this.replace(root, answer);
    if (!root && !isDone && !["nav-close", "nav-tab", "nav-open", "nav-message"].some((each) => headers.has(each))) {
      throw new Error(`${name}, with no markup and nothing to tell the user.`);
    }
    const [updates, content]: TestElement[][] = [[], []];
    if (root && root.tag !== "screen") flatten([root], updates, content);
    const passwords = new Map(this.fields(screen.content).filter(({ element }) => isChange && element.get("kind") === "password")
      .map(({ element, key }) => [key, this.valueOf(element, screen)]));
    const files = isDone && !isChange ? new Map<string, File>() : this.filesOn(screen);

    // 1. The control's own target, and then every update.
    const style = swapOf(control) ?? "outer";
    const target = targetOf(control.get("target"), control);
    const isEmptied = style === "inner" && method === "GET" && root?.tag === "response" && !root.children.length;
    if (target && (content.length || (isDone && (style === "delete" || isEmptied)))) {
      const swapped = screen.content?.swap(target, style, content);
      if (!swapped) {
        const ids = idsIn(screen.content).map((id) => `#${id}`).join(", ");
        throw new Error(`${name} for the target ${JSON.stringify(control.get("target"))} of ${control.name}, which is not on ${pathOf(screen.url)}`
          + ` or can't be replaced there. The ids there are ${ids || "none"}.`);
      }
      screen.content = swapped;
    }
    for (const update of updates) this.update(update);
    if (isDone && method !== "GET") {
      const groups = quotedList(headers.get("cache-group-invalidation"));
      for (const live of this.live) if ([...live.groups].some((group) => groups.has(group))) live.isStale = true;
    }

    // 2. A whole screen.
    if (root?.tag === "screen") {
      const open = styleOf(control.get("open"));
      const destination = open && this.make(open, screen, answer.url);
      this.display(root, destination ?? screen, answer, !!destination);
    }
    this.keep(passwords, screen, true);
    this.keepFiles(files, screen);

    // 3. Close, tab, open.
    const scope = scopeOf(headers.get("nav-close"));
    if (scope) this.close(scope, screen);
    const tab = headers.get("nav-tab");
    if (tab && this.tabs.some(({ element }) => element.id === tab)) this.tab = tab;
    const [, word, address] = /^(\w+) (.+)$/.exec(headers.get("nav-open") ?? "") ?? [];
    if (word === "browser") this.outside = { kind: "browser", value: new URL(address, answer.url).href };
    else if (word === "auth") {
      const [, callback, page] = /^(\S+) (.+)$/.exec(address) ?? [];
      this.leaveToSignIn(page ?? "", callback, answer.url);
    } else if (word) {
      const url = this.resolve(address, answer.url);
      const open = styleOf(word);
      if (!url || !open) throw new Error(`${name} with a \`Nav-Open\` that leads nowhere: ${headers.get("nav-open")}`);
      await this.load(this.make(open, this.visible, url)!);
    }
    if (headers.get("hyper-ask") === "push") this.outside = { kind: "push", value: "" };
    await this.settle();
  }

  /** On every live screen, and in the tabs. */
  private update(update: TestElement) {
    const setsValue = !update.children.length && !swapOf(update) && update.get("value") !== undefined;
    const target = targetOf(update.get("target"), update);
    for (const screen of this.live) {
      const input = setsValue && target ? screen.content?.first(target) : undefined;
      if (input && input.tag !== "file-field") screen.drafts.delete(input.uid);
      screen.content = screen.content?.apply(update) ?? screen.content;
    }
    for (const tab of this.tabs) {
      if (update.get("target") === `#tab-${tab.element.id}`) tab.element = tab.element.withAttributesOf(update);
    }
  }

  private leaveToSignIn(address: string, callback: string | undefined, base: URL) {
    const url = URL.canParse(address, base.href) ? new URL(address, base) : undefined;
    const state = url?.searchParams.get("state");
    if (!url || !state || !this.resolve(callback, base)) throw new Error(`Signing in needs an address with a \`state\`, and a callback on this server: ${address} ${callback}`);
    this.signIn = { callback: callback!, state };
    this.outside = { kind: "auth", value: url.href };
  }

  // Navigation

  /** Makes room for a screen. Undefined if the one it opens from has closed. */
  private make(style: OpenStyle, from: Screen, url: URL): Screen | undefined {
    const layer = this.layerOf(from);
    if (!layer) return;
    if (style === "replace") {
      Object.assign(from, { ...new Screen(url), isLinked: from.isLinked });
      return from;
    }
    const screen = new Screen(url);
    if (style === "push") layer.screens.push(screen);
    else layer.presented = new Layer(screen, style, layer);
    return screen;
  }

  /** The place in its layer from which `scope` closes, or undefined for the whole layer. */
  private firstClosed(scope: Scope, from: Screen, { screens, parent }: Layer) {
    const index = screens.indexOf(from);
    // The address of a sheet opens as a screen, and has to close as one.
    const linked = screens.findIndex(({ isLinked }) => isLinked);
    const first = scope === "screen" ? index : !parent && linked <= index ? linked : -1;
    return first > 0 ? first : undefined;
  }

  private closedBy(scope: Scope, from: Screen): Screen[] {
    const layer = this.layerOf(from);
    if (!layer) return [];
    const all = (layers: Layer[]) => layers.flatMap(({ screens }) => screens);
    if (scope === "root") return all(this.layers.find(({ stack }) => stack.includes(layer))!.stack).slice(1);
    const first = this.firstClosed(scope, from, layer);
    if (first) return [...layer.screens.slice(first), ...all(layer.stack.slice(1))];
    return layer.parent ? all(layer.stack) : [];
  }

  private close(scope: Scope, from: Screen) {
    const layer = this.layerOf(from);
    if (!layer) return;
    const first = this.firstClosed(scope, from, layer);
    if (scope === "root") {
      const base = this.layers.find(({ stack }) => stack.includes(layer))!;
      base.presented = undefined;
      base.screens = base.screens.slice(0, 1);
    } else if (first) {
      layer.screens = layer.screens.slice(0, first);
      if (scope === "screen") layer.presented = undefined;
    } else if (layer.parent) layer.parent.presented = undefined;
  }

  // Forms

  private isInput = ({ tag }: TestElement) => this.inputs.has(tag);

  private initial(element: TestElement) {
    const first = element.tag === "picker" ? element.children.find((each) => each.tag === "option" && !isDisabled(each))?.get("value")
      : element.tag === "stepper" ? element.get("min") : undefined;
    return element.get("value") ?? first ?? this.inputs.get(element.tag) ?? "";
  }
  private valueOf(element: TestElement, screen: Screen) {
    return screen.drafts.get(element.uid) ?? this.initial(element);
  }

  private fields(root: TestElement | undefined, form = ""): Field[] {
    if (!root) return [];
    const name = root.get("name");
    const isInput = this.isInput(root);
    const inner = root.tag === "form" ? keyOf(root) : form;
    return [
      ...(isInput && name !== undefined ? [{ element: root, name, key: `${form}/${name}` }] : []),
      ...root.children.filter((child) => !(isInput && child.tag === "fallback")).flatMap((child) => this.fields(child, inner)),
    ];
  }

  private savesItself(input: TestElement) {
    return (requestOf(input)?.method ?? "GET") !== "GET" && input.get("include") !== "form";
  }

  /** The form with an id, or the closest one around an element. */
  private formFor(id: string, element: TestElement, screen: Screen) {
    if (id === "" || id === "true") return this.formAround(element, screen);
    return screen.content?.first((each) => each.tag === "form" && each.id === id);
  }
  private formAround(element: TestElement, { content }: Screen) {
    const search = (root: TestElement): TestElement | undefined => {
      for (const child of root.children) {
        const found = search(child);
        if (found) return found;
      }
      return root.tag === "form" && root.first(({ uid }) => uid === element.uid) ? root : undefined;
    };
    return content && search(content);
  }

  /** The inputs whose values are sent. A disabled one's is not, as in HTML. */
  private sentFrom(source: TestElement) {
    return this.fields(source.tag === "form" ? source : source.with({ content: [] })).filter(({ element }) => !isDisabled(element));
  }

  /** What is sent: every input of a form, or only the control itself if it is an input. */
  private submitted(source: TestElement, screen: Screen): [string, string][] {
    const fields = this.sentFrom(source);
    return fields.flatMap(({ element, name }): [string, string][] => {
      const value = this.valueOf(element, screen);
      if (element.tag !== "multi-picker") return [[name, value]];
      const marker = element.get("marker");
      return [...(marker ? [[marker, "true"] as [string, string]] : []), ...value.split("\n").filter(Boolean).map((each): [string, string] => [name, each])];
    });
  }

  /** Puts back what was typed, after new markup. With `isWeak`, only where the server has no value of its own. */
  private keep(typed: Map<string, string>, screen: Screen, isWeak = false) {
    for (const { element, key } of this.fields(screen.content)) {
      const value = typed.get(key);
      if (value !== undefined && element.tag !== "hidden" && !(isWeak && element.get("value") !== undefined)) screen.drafts.set(element.uid, value);
    }
  }

  private filesOn(screen: Screen) {
    return new Map(this.fields(screen.content).flatMap(({ element, key }) => {
      const file = screen.files.get(element.uid);
      return file ? [[key, file] as const] : [];
    }));
  }
  /** No answer brings a file back, so it stays chosen when markup replaces its input. */
  private keepFiles(files: Map<string, File>, screen: Screen) {
    for (const { element, key } of this.fields(screen.content)) {
      const file = files.get(key);
      if (!file || element.tag !== "file-field") continue;
      screen.files.set(element.uid, file);
      screen.drafts.set(element.uid, file.name);
    }
  }

  // Requests

  /** Undefined for anything on another server. */
  private resolve(address: string | undefined, base: URL) {
    const url = address !== undefined && URL.canParse(address, base.href) ? new URL(address, base) : undefined;
    return url?.origin === this.home.origin ? url : undefined;
  }

  private async send(method: string, url: URL, kind: string, body?: URLSearchParams | FormData): Promise<Answer> {
    const name = `${method} ${pathOf(url)}`;
    for (let redirects = 0; redirects <= 20; redirects++) {
      const headers = new Headers({
        Accept: mimeType, "Hyper-Request": kind, "Hyper-Platform": "ios", "Hyper-Client": "ios", "Hyper-Catalogs": "core/1", ...this.headers,
      });
      const cookies = this.jar.for(url);
      if (cookies.length) headers.set("Cookie", cookies.map((pair) => pair.join("=")).join("; "));
      const response = await this.app.fetch(new Request(url, { method, headers, body }));
      this.jar.store(response.headers.getSetCookie(), url);
      const { status } = response;
      this.status = status;
      const location = response.headers.get("location");
      if ([301, 302, 303, 307, 308].includes(status) && location) {
        const next = this.resolve(location, url);
        if (!next) throw new Error(`${name} redirects to another server: ${location}`);
        if (status === 303 ? method !== "HEAD" : status < 303 && method === "POST") [method, body] = ["GET", undefined];
        url = next;
        continue;
      }
      const text = await response.text();
      const isMarkup = response.headers.get("content-type")?.split(";")[0].trim() === mimeType;
      return { status, headers: response.headers, url, root: isMarkup && text ? parse(text) : undefined, name: `${name} answered ${status}` };
    }
    throw new Error(`${name} redirects for ever.`);
  }
}

const pathOf = (url: URL) => url.pathname + url.search;
const keyOf = (form: TestElement) => form.id ?? "form";
const scopeOf = (text: string | null | undefined) => (["screen", "sheet", "root"] as const).find((each) => each === text);
const styleOf = (text: string | undefined) => (["push", "sheet", "cover", "replace"] as const).find((each) => each === text);

function requestOf(element: TestElement) {
  const method = methods.find((each) => element.get(each) !== undefined);
  return method ? { method: method.toUpperCase(), address: element.get(method)! } : undefined;
}

function isTappable(element: TestElement) {
  const trigger = element.get("trigger");
  if ((trigger !== undefined && trigger !== "tap") || element.tag === "form") return false;
  return !!requestOf(element) || element.get("ask") === "push" || ["close", "submit", "share", "share-url", "copy"].some((each) => element.get(each) !== undefined);
}

function markupOf({ root, name }: Answer) {
  if (!root) throw new Error(`${name}, without markup.`);
  return root;
}

function messageOf(header: string | null) {
  if (header === null) return;
  const [, tone, text] = /^(?:(accent|secondary|success|warning|danger) )?(.*)$/.exec(header)!;
  return { text: decodeURIComponent(text), ...(tone ? { tone } : {}) };
}

/** What an input holds after the user entered this. Throws for what the user could not choose. */
function entered(element: TestElement, entry: string | number | boolean | string[]): string {
  const options = element.children.filter(({ tag }) => tag === "option");
  const choose = (text: string) => {
    const option = options.find((each) => each.get("value") === text) ?? options.find((each) => each.get("label") === text);
    if (option && isDisabled(option)) throw new Error(`${element.name} has ${JSON.stringify(text)}, but it is disabled.`);
    if (option) return option.get("value") ?? "";
    if (element.get("custom") === "true") return text;
    throw new Error(`${element.name} has no option ${JSON.stringify(text)}. It has ${options.map((each) => each.get("label")).join(", ")}.`);
  };
  if (element.tag === "picker") return choose(String(entry));
  if (element.tag === "multi-picker") return [entry].flat().map((each) => choose(String(each))).join("\n");
  return Array.isArray(entry) ? entry.join("\n") : String(entry);
}

/** A `<response>` may hold others. */
function flatten(elements: readonly TestElement[], updates: TestElement[], content: TestElement[]) {
  for (const element of elements) {
    if (element.tag === "response") flatten(element.children, updates, content);
    else (element.tag === "update" ? updates : content).push(element);
  }
}

const isDisabled = (element: TestElement) => element.get("disabled") === "true";
const quotedList = (header: string | null) => new Set((header ?? "").split(",").map((part) => part.trim().replaceAll('"', "")).filter(Boolean));
const idsIn = (element?: TestElement): string[] => (element ? [...(element.id ? [element.id] : []), ...element.children.flatMap(idsIn)] : []);
