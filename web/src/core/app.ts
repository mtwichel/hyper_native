import {
  HyperElement, parseClose, parseOpen, parseSwap, parseTarget, ProtocolError, type CloseScope, type OpenStyle,
} from "./element.ts";
import { deviceHeaders } from "./device.ts";
import { Schemes } from "./links.ts";
import { parseMessage, type Message } from "./message.ts";
import { fetchesSuggestions, valuesOf } from "./options.ts";
import { Layer, Screen, type AppTab, type Place } from "./navigation.ts";
import { answerAddress, type SignIn, type SignInResult } from "./sign-in.ts";
import { quotedList, UnreachableError, type Response, type Transport } from "./transport.ts";

const mimeType = "application/vnd.hyper+xml";
/** Answers that mean the server can't do its work now. */
const outages = [500, 502, 503, 504];

/**
 * Returns the token to send as `Authorization: Bearer`, or nothing when nobody is signed in.
 *
 * `isRejected` is true after a 401. Then get a new one, even if the old one looks valid.
 */
export type BearerToken = (isRejected: boolean) => string | null | undefined | Promise<string | null | undefined>;

/**
 * Returns the token that the server needs to send this device a notification, or nothing without the
 * user's permission.
 *
 * Only when `mayAsk` is true may it ask the user for that.
 */
export type PushToken = (mayAsk: boolean) => string | null | undefined | Promise<string | null | undefined>;

export interface AppOptions {
  home: URL;
  transport: Transport;
  /** Maps each input's tag to the value it has when the server gave none. */
  inputs: ReadonlyMap<string, (element: HyperElement) => string>;
  catalogs: string[];
  version?: string;
  build?: string;
  token?: BearerToken;
  push?: PushToken;
  isDebug?: boolean;
  /** What may be opened outside the app, besides `http` and `https`. */
  schemes?: readonly string[];
  /** Returns what to tell the user if it didn't work. */
  openExternally?: (url: URL) => Promise<Message | undefined> | void;
  /** False if there is no share sheet here. */
  share?: (text: string) => Promise<boolean>;
  /** False if it didn't work. */
  copy?: (text: string) => Promise<boolean>;
  /** Opens a page for signing in. Without an address, waits for the one that `save` told about. */
  signIn?: (url?: URL) => Promise<SignInResult>;
  /** Runs after anything that a user can see has changed. */
  onChange?: () => void;
}

interface Field {
  element: HyperElement;
  name: string;
  /** The same after the server sends the form again. */
  key: string;
}

/**
 * The whole app: its shell, every live screen, and the rules in docs/protocol.md for what a
 * response does to them.
 */
export class HyperApp {
  tabs: AppTab[] = [];
  /** Set instead of `tabs` by an app that has none. */
  single?: Layer;
  shellError?: string;
  selectedTab = "";
  /** The latest thing to tell the user briefly. Each one is a new object. */
  message?: Message;

  private options: AppOptions;
  private schemes: Schemes;
  private saved?: string;
  private signingIn?: SignIn;
  /** An address to open, until the server has answered it with something else than a way to sign in. */
  private link?: { url: URL; isRefused: boolean };
  private delays = new Map<number, ReturnType<typeof setTimeout>>();
  private changes = new Map<number, number>();
  /** How many changes the server has reported, and the latest one of each cache group. */
  private changeCount = 0;
  private changedGroups = new Map<string, number>();
  /** The change that made everything out of date. */
  private expiry = 0;
  /** Closed screens that going back or forward can still show, oldest first. */
  private closed = new Map<string, Screen>();
  /** Screens that a response closed. The user is done with them. */
  private done = new Set<string>();
  /** Where this shell takes the token for notifications, and the one it has. */
  private pushTo?: URL;
  private pushToken?: string;

  constructor(options: AppOptions) {
    this.options = options;
    this.schemes = new Schemes(options.schemes);
  }

  stop() {
    for (const delay of this.delays.values()) clearTimeout(delay);
    this.options = { ...this.options, onChange: undefined };
  }

  private changed() {
    this.options.onChange?.();
  }
  private say(message: Message | undefined) {
    if (!message) return;
    this.message = message;
    this.changed();
  }
  private log(message: unknown) {
    console.warn("HyperNative:", message);
  }

  // What is live

  private get baseLayers() {
    return this.single ? [this.single] : this.tabs.map((tab) => tab.layer);
  }
  get baseLayer() {
    return this.single ?? this.tabs.find((tab) => tab.id === this.selectedTab)?.layer;
  }
  private get liveScreens() {
    return this.baseLayers.flatMap((layer) => layer.stack).flatMap((layer) => layer.screens);
  }
  get visibleScreen() {
    return this.baseLayer?.top.visibleScreen;
  }
  /** Undefined once the screen has been closed. */
  private layerOf(screen: Screen) {
    return this.baseLayers.flatMap((layer) => layer.stack).find((layer) => layer.screens.includes(screen));
  }

  // Loading

  /**
   * Pass what `save` returned before the page went away, to return to the same place. Or pass
   * the address the page was opened with as `link`.
   */
  async start({ restoring, link }: { restoring?: string | null; link?: URL } = {}) {
    this.saved = restoring ?? this.saved;
    const waiting = link ?? this.resolve(this.readSaved()?.link, this.options.home);
    if (waiting) this.link = { url: waiting, isRefused: false };
    this.shellError = undefined;
    this.changed();
    try {
      const response = await this.send("GET", this.options.home, "app");
      const root = this.document(response);
      if (root.tag !== "app") throw new ProtocolError(`${this.options.home} did not answer with an <app>.`);
      // With an error, it is not the app that was saved, but a way to sign in.
      this.build(root, response, response.status < 400 ? this.readSaved() : undefined);
      await this.settle();
    } catch (error) {
      this.shellError = this.describe(error);
      this.changed();
    }
  }

  /** Whether the first screen of a new shell is loading. That may not answer with yet another shell. */
  private isReplaced = false;

  private async replace(shell: HyperElement, response: Response) {
    // Going back must not show what someone saw before they signed in or out.
    for (const { key } of [...this.liveScreens, ...this.closed.values()]) this.done.add(key);
    this.closed.clear();
    this.build(shell, response);
    this.isReplaced = true;
    try {
      await this.settle();
    } finally {
      this.isReplaced = false;
    }
  }

  private build(shell: HyperElement, { status, url: base }: Response, restoring?: Json) {
    // Also when the shell is only a way to sign in. That is where it began.
    const waiting = this.readSaved()?.signIn;
    this.saved = undefined;
    const layer = (url: URL, tab: string | null, title?: string) => {
      const layer = new Layer(new Screen(url, title));
      const old = list(restoring?.layers).find((old) => old.tab === tab);
      if (old) this.restore(old, layer);
      return layer;
    };
    const href = this.resolve(shell.get("href"), base);
    this.single = href && layer(href, null);
    this.tabs = shell.children.filter((child) => child.tag === "tab").flatMap((element) => {
      const url = this.resolve(element.get("href"), base);
      if (element.id && url) return [{ id: element.id, url, element, layer: layer(url, element.id, element.get("title")) }];
      this.log("A <tab> needs an id and an href on this server.");
      return [];
    });
    this.selectedTab = (this.tabs.find((tab) => tab.id === restoring?.tab) ?? this.tabs[0])?.id ?? "";
    const start = this.resolve(shell.get("start"), base);
    // The server has the last word on who may see an address, so it is asked once, whoever is signed in.
    if (this.link && (status < 400 || !this.link.isRefused)) this.follow(this.link.url);
    else if (start && !this.link && !restoring) this.follow(start);
    this.pushTo = this.resolve(shell.get("push"), base);
    this.pushToken = undefined;
    this.refreshPush();
    this.changed();
    if (isJson(waiting)) void this.signIn({ callback: String(waiting.callback), state: String(waiting.state) });
  }

  /** Shows the screen at an address: in the tab that starts there, or on top of the closest one. */
  private follow(link: URL) {
    if (isSame(link, this.options.home)) return (this.link = undefined);
    const closeness = ({ url }: AppTab) =>
      isSame(url, link) ? Infinity : link.pathname.startsWith(url.pathname.replace(/\/?$/, "/")) ? url.pathname.length : 0;
    const selected = this.tabs.find((tab) => tab.id === this.selectedTab);
    const tab = this.tabs.reduce((best, tab) => (best && closeness(best) >= closeness(tab) ? best : tab), selected);
    const layer = this.single ?? tab?.layer;
    if (!layer) return;
    if (tab) this.selectedTab = tab.id;
    if (isSame(tab?.url ?? layer.root.url, link)) {
      layer.path = [];
      layer.presented = undefined;
    } else if (!isSame(layer.top.visibleScreen.url, link)) {
      const screen = new Screen(link);
      screen.isLinked = true;
      layer.top.path = [...layer.top.path, screen];
    }
  }

  /** Opens a link from outside the app. False if it leads to another server. */
  async openLink(address: string): Promise<boolean> {
    const url = this.resolve(address, this.options.home);
    if (!url || url.username || url.password) {
      this.log(`Not a link to this server: ${address}`);
      return false;
    }
    url.hash = "";
    this.link = { url, isRefused: false };
    // If there is nothing yet, it opens with the shell.
    if (!this.baseLayers.length) return true;
    this.navigate(() => this.follow(url));
    // Also if it was there already, since something may have happened to it.
    if (this.link && this.visibleScreen) await this.load(this.visibleScreen);
    return true;
  }

  /** Moves a screen that was opened by its address to the tab that the server says it belongs to. */
  private move(screen: Screen, id: string | undefined) {
    const tab = this.tabs.find((tab) => tab.id === id);
    const layer = this.layerOf(screen);
    if (!tab || !layer?.path.includes(screen) || tab.layer.stack.includes(layer)) return;
    const isVisible = screen === this.visibleScreen;
    this.navigate(() => {
      layer.path = layer.path.filter((each) => each !== screen);
      tab.layer.top.path = [...tab.layer.top.path, screen];
      if (isVisible) this.selectedTab = tab.id;
    });
  }

  /**
   * Loads the visible screen if it never was, or if a change made it out of date. Runs after
   * everything that can reveal a screen.
   */
  private async settle() {
    const screen = this.visibleScreen;
    if (screen && (screen.phase === "idle" || screen.isStale)) await this.load(screen);
  }

  /**
   * Pass how long the page was hidden, in milliseconds. After a while, other people and devices
   * have changed things that no response told this app about.
   */
  async comeBack(after: number) {
    // The user may have been in the settings.
    this.refreshPush();
    if (after >= 60_000) {
      this.expiry = ++this.changeCount;
      for (const screen of this.liveScreens) screen.isStale = true;
    } else if (!this.visibleScreen?.outdatedSince) return;
    await this.settle();
  }

  /** Fetches a screen, keeping what it shows and what the user has typed meanwhile. */
  async load(screen: Screen): Promise<void> {
    const load = ++screen.latestLoad;
    const start = this.changeCount;
    const isRefresh = screen.content !== undefined;
    if (!isRefresh) {
      screen.phase = "loading";
      this.changed();
    }
    try {
      const isLink = this.link && isSame(this.link.url, screen.url);
      const response = await this.send("GET", screen.url, "screen");
      if (load !== screen.latestLoad) return;
      if (isLink && response.status !== 401 && !outages.includes(response.status)) this.link = undefined;
      if (isRefresh && outages.includes(response.status)) throw new OutageError(`Status ${response.status}`);
      const root = this.document(response);
      const isRefused = isLink && root.tag === "app" && response.status === 401;
      if (isRefused) this.link = { url: screen.url, isRefused };
      if (root.tag === "app" && (isRefused || !this.isReplaced)) {
        // An older screen may still be loading when the user has already signed in again.
        if (this.layerOf(screen)) await this.replace(root, response);
        return;
      }
      if (root.tag !== "screen") throw new ProtocolError(`${screen.url} answered with <${root.tag}>, not a <screen>.`);
      if (isRefresh && response.status >= 400) throw new Error(`Status ${response.status}`);
      screen.url = response.url;
      if (screen.isLinked && !isRefresh) this.move(screen, root.get("tab"));
      this.display(root, screen, response, start, true);
      // Something changed on the way here.
      if (screen.isStale && screen === this.visibleScreen) return await this.load(screen);
      // The screen lists everything, but the user is still searching.
      const search = root.first((element) => element.tag === "search");
      if (search && screen.drafts.get(search.uid)) await this.perform(search, screen, true);
    } catch (error) {
      if (load !== screen.latestLoad) return;
      const message = this.describe(error);
      if (!isRefresh) {
        screen.phase = "failed";
        screen.failure = message;
      } else if (isOutage(error)) {
        screen.outdatedSince = screen.loadedAt;
        screen.isStale = true;
      }
      this.changed();
    }
  }

  /** `start` is the `changeCount` when the request was sent. `isLoad` keeps what the user has typed. */
  private display(root: HyperElement, screen: Screen, response: Response, start: number, isLoad: boolean) {
    const typed = new Map<string, string>();
    if (!screen.content) {
      for (const [key, value] of Object.entries(screen.restoredInput)) typed.set(key, value);
      screen.restoredInput = {};
    } else if (isLoad) {
      for (const { element, key } of this.fields(screen.content)) {
        const draft = screen.drafts.get(element.uid);
        if (draft !== undefined && !this.isSaved(element)) typed.set(key, draft);
      }
    }
    screen.drafts = new Map();
    if (isLoad) screen.loadedInput = {};
    for (const { element, key } of this.fields(root)) {
      const draft = typed.get(key);
      if (draft !== undefined) screen.drafts.set(element.uid, draft);
      if (isLoad) screen.loadedInput[key] = this.initialValue(element);
    }
    screen.content = root;
    screen.groups = quotedList(response.headers.get("cache-groups"));
    screen.isStale = this.expiry > start || [...screen.groups].some((group) => (this.changedGroups.get(group) ?? 0) > start);
    screen.loadedAt = new Date();
    screen.outdatedSince = undefined;
    screen.phase = "loaded";
    this.changed();
  }

  /** An input that saves itself has nothing to keep once the server has answered. */
  private isSaved(input: HyperElement) {
    return (input.request?.method ?? "GET") !== "GET" && !this.delays.has(input.uid) && !this.changes.has(input.uid);
  }

  // Saving

  /**
   * Where the user is and what they have entered but not sent, to pass to `start` later. No
   * content, since the server has a newer copy.
   */
  save(): string | undefined {
    // Not restored yet, such as when the server could not be reached.
    if (!this.baseLayers.length) return this.saved;
    const saved = (layer: Layer, tab: string | null): object => ({
      tab,
      cover: layer.style === "cover",
      screens: layer.screens.map((screen) => ({
        key: screen.key, url: screen.url.href, title: screen.title, linked: screen.isLinked, input: this.unsent(screen),
      })),
      presented: layer.presented && saved(layer.presented, null),
    });
    const layers = this.single ? [saved(this.single, null)] : this.tabs.map((tab) => saved(tab.layer, tab.id));
    return JSON.stringify({ tab: this.selectedTab, layers, link: this.link?.url.href, signIn: this.signingIn });
  }

  /** Input the server does not have. Passwords are never saved. */
  private unsent(screen: Screen) {
    if (!screen.content) return screen.restoredInput;
    const input: Record<string, string> = {};
    for (const { element, key } of this.fields(screen.content)) {
      if ((element.request?.method ?? "GET") !== "GET" || element.get("kind") === "password") continue;
      const value = this.value(element, screen);
      if (value !== screen.loadedInput[key]) input[key] = value;
    }
    return input;
  }

  private readSaved(): Json | undefined {
    try {
      const saved: unknown = JSON.parse(this.saved ?? "null");
      return isJson(saved) ? saved : undefined;
    } catch (error) {
      this.log(`Could not restore: ${error}`);
    }
  }

  /**
   * Screens load when the user sees them, like any others. The root keeps its URL, since the
   * shell knows best where a tab starts.
   */
  private restore(old: Json, layer: Layer) {
    const [root, ...path] = list(old.screens);
    layer.root.restoredInput = strings(root?.input);
    layer.path = path.flatMap((screen) => this.restoreScreen(screen) ?? []);
    if (!isJson(old.presented)) return;
    const [first] = list(old.presented.screens);
    const sheet = first && this.restoreScreen(first);
    if (!sheet) return;
    layer.presented = new Layer(sheet, old.presented.cover === true ? "cover" : "sheet", layer);
    this.restore(old.presented, layer.presented);
  }

  private restoreScreen({ key, url, title, linked, input }: Json) {
    const here = this.resolve(String(url), this.options.home);
    if (!here) return;
    const screen = new Screen(here, String(title ?? ""), typeof key === "string" ? key : undefined);
    screen.restoredInput = strings(input);
    screen.isLinked = linked === true;
    return screen;
  }

  // Places in the browser's history

  /** What the user sees now, and what is under it. Undefined before there is anything. */
  get place(): Place | undefined {
    const base = this.baseLayer;
    return base && {
      tab: this.single ? "" : this.selectedTab,
      layers: base.stack.map((layer) => ({
        cover: layer.style === "cover",
        screens: layer.screens.map(({ key, url, title }) => ({ key, url: url.href, title })),
      })),
    };
  }

  /** Whether a screen is still there, in the same tab. */
  isLive(key: string, id: string) {
    const base = this.single ?? this.tabs.find((tab) => tab.id === id)?.layer;
    return !!base?.stack.some((layer) => layer.screens.some((screen) => screen.key === key));
  }
  isDone(key: string) {
    return this.done.has(key);
  }

  /** Returns to a place. False if the shell it was in has gone. */
  go(place: Place): boolean {
    const base = this.single && !place.tab ? this.single : this.tabs.find((tab) => tab.id === place.tab)?.layer;
    if (!base) return false;
    const live = new Map([...this.closed, ...this.liveScreens.map((screen) => [screen.key, screen] as const)]);
    const find = ({ key, url, title }: { key: string; url: string; title: string }) => {
      const here = this.resolve(url, this.options.home);
      return live.get(key) ?? (here && new Screen(here, title, key));
    };
    const old = new Map(base.stack.map((layer) => [layer.root.key, layer]));
    this.navigate(() => {
      if (place.tab) this.selectedTab = place.tab;
      let layer = base;
      for (const [index, { cover, screens }] of place.layers.entries()) {
        const found = screens.flatMap((screen) => find(screen) ?? []);
        if (index > 0) {
          if (!found[0]) break;
          const same = old.get(found[0].key);
          layer = layer.presented = same?.parent === layer ? same : new Layer(found[0], cover ? "cover" : "sheet", layer);
        }
        layer.path = found.slice(1);
      }
      layer.presented = undefined;
    });
    void this.settle();
    return true;
  }

  /** Every change of the stacks goes through here, so that closed screens can come back. */
  private navigate(change: () => void) {
    const before = this.liveScreens;
    change();
    const live = new Set(this.liveScreens);
    for (const screen of before) {
      if (!live.has(screen)) this.closed.set(screen.key, screen);
    }
    for (const screen of live) this.closed.delete(screen.key);
    for (const key of this.closed.keys()) {
      if (this.closed.size <= 20) break;
      this.closed.delete(key);
    }
    this.changed();
  }

  // What the user does

  /** Runs a control, asking its question first. */
  async tap(element: HyperElement, screen: Screen) {
    if (!element.question) return this.perform(element, screen);
    screen.confirming = element;
    this.changed();
  }

  /** Stores what the user entered, and runs the input's control if it has one, after `delay` ms. */
  enter(value: string, element: HyperElement, screen: Screen, delay = 0) {
    if (screen.drafts.get(element.uid) === value) return;
    screen.drafts.set(element.uid, value);
    this.changed();
    const { trigger } = element;
    if (!element.request || (trigger !== undefined && trigger !== "change")) return;
    clearTimeout(this.delays.get(element.uid));
    this.delays.set(element.uid, setTimeout(() => {
      this.delays.delete(element.uid);
      void this.perform(element, screen, true);
    }, delay));
  }

  /** Stores a suggestion that the user chose. That is no reason to ask for more of them. */
  fillIn(value: string, element: HyperElement, screen: Screen) {
    if (!fetchesSuggestions(element)) return this.enter(value, element, screen);
    clearTimeout(this.delays.get(element.uid));
    this.delays.delete(element.uid);
    screen.drafts.set(element.uid, value);
    this.changed();
  }

  async appear(element: HyperElement, screen: Screen) {
    if (screen.appeared.has(element.uid)) return;
    screen.appeared.add(element.uid);
    await this.perform(element, screen);
  }

  /** One round of `trigger="every 5s"`. */
  async poll(element: HyperElement, screen: Screen) {
    if (screen === this.visibleScreen) await this.perform(element, screen);
  }

  // These change at once. The promise ends when the screen they reveal is up to date.

  select(tab: string) {
    if (this.tabs.some(({ id }) => id === tab)) this.navigate(() => (this.selectedTab = tab));
    return this.settle();
  }

  setPath(path: readonly Screen[], layer: Layer) {
    this.navigate(() => (layer.path = path));
    return this.settle();
  }

  /** Closes the sheet over a layer. */
  dismiss(over: Layer) {
    this.navigate(() => (over.presented = undefined));
    return this.settle();
  }

  // Running a control

  async perform(element: HyperElement, screen: Screen, replacesEarlier = false): Promise<void> {
    if (element.close) {
      this.close(element.close, screen);
      return this.settle();
    }
    if (element.isHandedOver) return this.handOver(element.get("share"), element.get("copy") ?? "");
    if (element.asksForPush) return this.askForPush(element, screen);

    let control = element;
    const id = element.get("submit");
    if (id !== undefined) {
      const form = this.formFor(id, element, screen);
      if (!form) return this.log(`No form to submit: ${id}`);
      control = form;
    }
    if (!control.request) return;
    const { method, address } = control.request;

    if (control.isSignIn) return this.startSignIn(address, control.get("callback"), screen);
    if (control.open === "browser") return this.leave(address, screen.url);
    const url = this.resolve(address, screen.url);
    if (!url) return this.log(`Not on this server: ${address}`);

    const values = this.submitted(control, screen).toString();
    if (method === "GET" && values) {
      url.hash = "";
      url.search += (url.search ? "&" : "?") + values;
    }

    if (method === "GET" && (control.open || control.get("target") === undefined)) {
      // A second tap while the first is still animating.
      if (screen !== this.visibleScreen) return;
      return this.open(url, control.open ?? "push", screen, element.get("loading-title"));
    }

    if (!replacesEarlier && screen.busy.has(element.uid)) return;
    // A replaced request is ignored when its answer arrives.
    const change = (this.changes.get(element.uid) ?? 0) + 1;
    const isLatest = () => change === this.changes.get(element.uid);
    this.changes.set(element.uid, change);
    screen.busy.add(element.uid);
    this.changed();
    const start = this.changeCount;
    try {
      const response = await this.send(method, url, "fragment", method === "GET" ? undefined : values);
      if (!isLatest()) return;
      await this.apply(response, method, start, control, screen);
      if (response.headers.get("hyper-ask") === "push" && this.visibleScreen) {
        await this.askForPush(HyperElement.parse("<button/>"), this.visibleScreen);
      }
    } catch (error) {
      const message = this.describe(error);
      // A failed poll will try again by itself, and suggestions only help.
      if (isLatest() && typeof control.trigger !== "number" && !fetchesSuggestions(control)) screen.errorMessage = message;
    } finally {
      if (isLatest()) {
        this.changes.delete(element.uid);
        screen.busy.delete(element.uid);
      }
      this.changed();
    }
  }

  // Notifications

  /** Gives the server the token, if it is another one than it has. Never asks the user. */
  refreshPush() {
    if (this.options.push && this.pushTo) this.register(false).catch((error) => this.log(error));
  }

  private async askForPush(element: HyperElement, screen: Screen) {
    if (screen.busy.has(element.uid)) return;
    screen.busy.add(element.uid);
    this.changed();
    const start = this.changeCount;
    try {
      const response = await this.register(true);
      if (response) await this.apply(response, "POST", start, element, screen);
    } catch (error) {
      screen.errorMessage = this.describe(error);
    } finally {
      screen.busy.delete(element.uid);
      this.changed();
    }
  }

  /** Undefined if there was nothing to tell the server. */
  private async register(mayAsk: boolean): Promise<Response | undefined> {
    const { push } = this.options;
    const { pushTo: url } = this;
    if (!push || !url) return void this.log("Notifications need a push function, and an <app push>.");
    const token = (await push(mayAsk)) || undefined;
    // Someone has signed in or out meanwhile.
    if (url !== this.pushTo) return void this.refreshPush();
    const old = this.pushToken;
    if (!mayAsk && token === old) return;
    this.pushToken = token;
    const known = token ?? old;
    const body = new URLSearchParams({ ...(known ? { token: known } : {}), permission: token ? "granted" : "denied" });
    let isDone = false;
    try {
      const response = await this.send("POST", url, "fragment", body.toString());
      isDone = response.status < 400;
      return response;
    } finally {
      // It is sent again next time.
      if (!isDone && url === this.pushTo) this.pushToken = old;
    }
  }

  private async apply(response: Response, method: string, sentAt: number, control: HyperElement, screen: Screen) {
    const succeeded = response.status < 400;
    const updates: HyperElement[] = [];
    const content: HyperElement[] = [];
    let newScreen: HyperElement | undefined;
    const message = parseMessage(response.headers.get("nav-message"));
    let isNothing = false;

    if (response.body) {
      const root = this.document(response);
      if (root.tag === "app") {
        if (response.status !== 401 || this.layerOf(screen)) {
          this.say(message);
          await this.replace(root, response);
        }
        return;
      }
      if (root.tag === "screen") newScreen = root;
      else flatten([root], updates, content);
      isNothing = root.tag === "response" && !root.children.length;
    } else if (!succeeded && !navigates(response)) throw new Error(`Status ${response.status}`);

    // 1. The control's own target, then out-of-band updates.
    const style = parseSwap(control.get("swap")) ?? "outer";
    const target = parseTarget(control.get("target"), control);
    if (target && (content.length || (style === "delete" && succeeded) || (style === "inner" && method === "GET" && succeeded && isNothing))) {
      const swapped = screen.content?.swap(target, style, content);
      if (swapped) screen.content = swapped;
      else this.log(`No target ${control.get("target")} on ${screen.url}`);
    }
    for (const update of updates) this.applyEverywhere(update);

    let start = sentAt;
    if (succeeded && method !== "GET") {
      const groups = quotedList(response.headers.get("cache-group-invalidation"));
      // What it brings along already has the change.
      start = ++this.changeCount;
      for (const group of groups) this.changedGroups.set(group, start);
      for (const live of this.liveScreens) {
        if ([...live.groups].some((group) => groups.has(group))) live.isStale = true;
      }
    }

    // 2. A whole screen.
    if (newScreen) {
      const destination = (control.open && this.make(control.open, screen, response.url)) ?? screen;
      this.display(newScreen, destination, response, start, false);
    }

    // 3. The message, and navigation: close, tab, open.
    this.say(message);
    const scope = parseClose(response.headers.get("nav-close"));
    if (scope) this.close(scope, screen, true);
    const tab = response.headers.get("nav-tab");
    if (tab && this.tabs.some(({ id }) => id === tab)) this.navigate(() => (this.selectedTab = tab));
    const [, word, address] = /^(\w+) (.+)$/.exec(response.headers.get("nav-open") ?? "") ?? [];
    if (word === "auth") {
      const [, callback, page] = /^(\S+) (.+)$/.exec(address) ?? [];
      this.startSignIn(page ?? "", callback, screen, response.url);
    }
    const open = parseOpen(word);
    // It can take a moment to see whether that worked.
    if (open === "browser") void this.leave(address, response.url);
    const url = this.resolve(address, response.url);
    if (open && url && this.visibleScreen) await this.open(url, open, this.visibleScreen);
    await this.settle();
  }

  private applyEverywhere(update: HyperElement) {
    for (const screen of this.liveScreens) screen.content = screen.content?.apply(update) ?? screen.content;
    for (const tab of this.tabs) {
      if (update.get("target") === `#tab-${tab.id}`) tab.element = tab.element.withAttributesOf(update);
    }
    this.changed();
  }

  // Navigation

  /** Undefined for anything that may not be opened outside the app. */
  external(address: string, base: URL) {
    return this.schemes.resolve(address, base);
  }

  // Signing in

  private startSignIn(address: string, callback: string | undefined, screen: Screen, base = screen.url) {
    const url = URL.parse(address, base);
    const path = this.resolve(callback, base);
    const state = url?.searchParams.get("state");
    if (!url || !/^https?:$/.test(url.protocol) || !path || !state) {
      return this.log(`Signing in needs a web address with a state, and a callback on this server: ${address}`);
    }
    void this.signIn({ callback: path.pathname + path.search, state }, url, screen);
  }

  /** `url` is undefined if the page is open already, from before this app started. */
  private async signIn(signIn: SignIn, url?: URL, screen?: Screen) {
    this.signingIn = signIn;
    const result = (await this.options.signIn?.(url)) ?? "failed";
    // Only the latest one counts, and only once.
    if (this.signingIn !== signIn) return;
    this.signingIn = undefined;
    if (result === "failed") return this.say({ text: "Couldn't open the page to sign in.", tone: "danger" });
    const address = answerAddress(signIn, result);
    // Someone else's link, which could sign this user in to their account.
    if (!address) return this.say({ text: "Signing in didn't work. Please try again.", tone: "danger" });
    const from = screen && this.layerOf(screen) ? screen : this.visibleScreen;
    if (!from) return;
    const start = this.changeCount;
    try {
      const response = await this.send("GET", this.resolve(address, this.options.home)!, "fragment");
      // A GET only because the way back is one. It changes things like a form.
      await this.apply(response, "POST", start, HyperElement.parse("<sign-in/>"), from);
    } catch (error) {
      // Nobody waits for the answer to that.
      if (result === "cancelled") return this.log(error);
      from.errorMessage = this.describe(error);
      this.changed();
    }
  }

  private async handOver(share: string | undefined, copy: string) {
    if (share !== undefined && (await this.options.share?.(share))) return;
    const isCopied = await this.options.copy?.(share ?? copy);
    this.say({ text: isCopied ? "Copied" : "Couldn't copy this." });
  }

  private async leave(address: string, base: URL) {
    const url = this.external(address, base);
    if (url) this.say((await this.options.openExternally?.(url)) || undefined);
    else if (this.options.isDebug) this.log(`Not an allowed scheme: ${address}`);
  }

  private async open(url: URL, style: OpenStyle, from: Screen, title?: string) {
    const destination = this.make(style, from, url, title);
    if (destination) await this.load(destination);
  }

  /** Makes room for a screen that opens from another one. Undefined if that one has closed. */
  private make(style: OpenStyle, from: Screen, url: URL, title?: string): Screen | undefined {
    const layer = this.layerOf(from);
    if (!layer || style === "browser") return;
    if (style === "replace") {
      from.url = url;
      from.content = undefined;
      from.loadingTitle = title ?? "";
      this.changed();
      return from;
    }
    const destination = new Screen(url, title);
    this.navigate(() => {
      if (style === "push") layer.path = [...layer.path, destination];
      else layer.presented = new Layer(destination, style, layer);
    });
    return destination;
  }

  private close(scope: CloseScope, from: Screen, isDone = false) {
    const layer = this.layerOf(from);
    if (!layer) return;
    const before = this.liveScreens;
    this.navigate(() => {
      const index = layer.path.indexOf(from);
      const linked = layer.path.findIndex((screen) => screen.isLinked);
      if (scope === "root") {
        const base = this.baseLayers.find((base) => base.stack.includes(layer))!;
        base.presented = undefined;
        base.path = [];
      } else if (scope === "screen" && index >= 0) {
        layer.path = layer.path.slice(0, index);
        layer.presented = undefined;
      } else if (layer.parent) layer.parent.presented = undefined;
      // The address of a sheet opens as a screen, and has to close as one.
      else if (scope === "sheet" && linked >= 0 && linked <= index) layer.path = layer.path.slice(0, linked);
    });
    if (!isDone) return;
    const live = new Set(this.liveScreens);
    for (const screen of before) if (!live.has(screen)) this.done.add(screen.key);
  }

  // Forms

  /** What an input shows: the user's draft, or else the server's value. */
  value(element: HyperElement, screen: Screen) {
    return screen.drafts.get(element.uid) ?? this.initialValue(element);
  }
  private initialValue(element: HyperElement) {
    return element.get("value") ?? this.options.inputs.get(element.tag)?.(element) ?? "";
  }

  private fields(root: HyperElement, form = ""): Field[] {
    const name = root.get("name");
    const isInput = this.options.inputs.has(root.tag);
    const inner = root.tag === "form" ? (root.id ?? "form") : form;
    return [
      ...(isInput && name !== undefined ? [{ element: root, name, key: `${form}/${name}` }] : []),
      // The fallback of an input is not on screen, since the app knows what it stands in for.
      ...root.children.filter((child) => !(isInput && child.tag === "fallback")).flatMap((child) => this.fields(child, inner)),
    ];
  }

  private submitted(control: HyperElement, screen: Screen) {
    const fields = this.fields(control.tag === "form" ? control : control.with({ children: [] }));
    return new URLSearchParams(fields.flatMap(({ element, name }) => valuesOf(element, this.value(element, screen)).map((value) => [name, value])));
  }

  /** The form with an id, or the closest one around an element when `id` is empty or "true". */
  private formFor(id: string, element: HyperElement, screen: Screen) {
    const isAround = id === "" || id === "true";
    const search = (root: HyperElement): HyperElement | undefined => {
      for (const child of root.children) {
        const found = search(child);
        if (found) return found;
      }
      if (root.tag !== "form") return;
      return (isAround ? root.first(({ uid }) => uid === element.uid) : root.id === id) ? root : undefined;
    };
    return screen.content && search(screen.content);
  }

  /** Taps the button that submits the form around an input, as the Enter key does. */
  submitFrom(input: HyperElement, screen: Screen) {
    const form = this.formFor("", input, screen);
    const button = form && screen.content?.first((element) => {
      const id = element.get("submit");
      return id !== undefined && element.get("disabled") !== "true" && this.formFor(id, element, screen)?.uid === form.uid;
    });
    if (button) void this.tap(button, screen);
  }

  // Requests

  /** Undefined for anything outside the app's own origin. */
  resolve(address: unknown, base: URL): URL | undefined {
    const url = typeof address === "string" ? URL.parse(address, base) : null;
    return url?.origin === this.options.home.origin ? url : undefined;
  }

  private async send(method: string, url: URL, kind: string, body?: string): Promise<Response> {
    const { transport, catalogs } = this.options;
    const send = (token?: string | null) => transport({
      method, url, body,
      headers: {
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        Accept: mimeType,
        "Hyper-Request": kind,
        "Hyper-Platform": "web",
        "Hyper-Catalogs": catalogs.join(", "),
        ...deviceHeaders(this.options),
        ...(method !== "GET" && this.pushToken && /^[!-~]+$/.test(this.pushToken) ? { "Hyper-Push-Token": this.pushToken } : {}),
        ...(body === undefined ? {} : { "Content-Type": "application/x-www-form-urlencoded" }),
      },
    });
    let token: string | null | undefined;
    try {
      token = await this.options.token?.(false);
    } catch (cause) {
      // Such as a service that can't be reached to renew it.
      throw new OutageError("No token", { cause });
    }
    let response = await send(token);
    if (response.status === 401) {
      const fresh = await this.newToken();
      if (fresh && fresh !== token) response = await send(fresh);
    }
    // A redirect may have led away from the app's own server.
    if (!this.resolve(response.url.href, this.options.home)) throw new Error(`Redirected to ${response.url}`);
    return response;
  }

  private async newToken() {
    try {
      return await this.options.token?.(true);
    } catch (error) {
      // The user has to sign in again, which is what the response is about.
      this.log(`No new token: ${error}`);
    }
  }

  /** Markup is used whatever its status. Other bodies, such as a proxy's error page, are not. */
  private document({ status, headers, body }: Response) {
    if (headers.get("content-type")?.split(";")[0].trim() === mimeType) return HyperElement.parse(body);
    // A page that isn't from this server, such as a hotel's sign-in page.
    throw new (status < 400 ? OutageError : Error)(`Status ${status}, without markup`);
  }

  private describe(error: unknown) {
    this.log(error);
    if (error instanceof ProtocolError && this.options.isDebug) return error.message;
    if (error instanceof UnreachableError) return "Can't reach the server. Check your connection and try again.";
    return "Something went wrong. Please try again.";
  }
}

/** The server was reached, but can't do its work now. */
class OutageError extends Error {}
const isOutage = (error: unknown) => error instanceof OutageError || error instanceof UnreachableError;

/** Whether a response without markup still says what should happen. */
const navigates = ({ headers }: Response) => ["nav-close", "nav-tab", "nav-open", "nav-message"].some((name) => headers.has(name));
/** Whether two addresses on this server have the same screen. */
const isSame = (a: URL, b: URL) => a.pathname + a.search === b.pathname + b.search;

/** A `<response>` may hold others, so servers can compose them. */
function flatten(elements: readonly HyperElement[], updates: HyperElement[], content: HyperElement[]) {
  for (const element of elements) {
    if (element.tag === "response") flatten(element.children, updates, content);
    else (element.tag === "update" ? updates : content).push(element);
  }
}

// What was saved is read with care, since another version of the app may have written it.

type Json = Record<string, unknown>;
const isJson = (value: unknown): value is Json => typeof value === "object" && value !== null && !Array.isArray(value);
const list = (value: unknown) => (Array.isArray(value) ? value.filter(isJson) : []);
const strings = (value: unknown) =>
  Object.fromEntries(Object.entries(isJson(value) ? value : {}).filter((entry): entry is [string, string] => typeof entry[1] === "string"));
