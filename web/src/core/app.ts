import {
  HyperElement, parseClose, parseOpen, parseSwap, parseTarget, ProtocolError, type CloseScope, type OpenStyle,
} from "./element.ts";
import { deviceHeaders } from "./device.ts";
import { withoutQuery, type HyperEvent } from "./events.ts";
import { Schemes } from "./links.ts";
import { isRunByHand, locationAsked, locationHeader, type Location } from "./location.ts";
import { parseMessage, type Message } from "./message.ts";
import { parseSignal, type Signal } from "./signal.ts";
import { controlOf, fetchesSuggestions, sentBy, type Option } from "./options.ts";
import { normalized } from "./phone.ts";
import { canShrink, sizeText } from "./files.ts";
import { Layer, Screen, type AppTab, type Place } from "./navigation.ts";
import { parseUpload, typeOf, uploadFile, UploadError, type Uploader } from "./upload.ts";
import { answerAddress, type SignIn, type SignInResult } from "./sign-in.ts";
import { parseTheme, type ServerTheme } from "./theme.ts";
import { takeDue, track, untilDue } from "./timers.ts";
import { quotedList, UnreachableError, type Response, type Transport } from "./transport.ts";
import { wordsOf, type OwnWords, type Words } from "./words.ts";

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
  /** Sends files to a storage service. */
  uploader?: Uploader;
  /** Makes an image fit a number of pixels, or returns undefined to leave it as it is. */
  shrink?: (file: File, pixels: number) => Promise<File | undefined>;
  push?: PushToken;
  /** Where the last `<theme>` is kept, for the next time the page opens. */
  themeStorage?: { read(): string | null; write(markup: string | undefined): void };
  /** What the app says instead of the English words. */
  words?: OwnWords;
  isDebug?: boolean;
  /** Whether a tag has a component, so that its `<fallback>` is not shown. */
  isKnown?: (tag: string) => boolean;
  /** What may be opened outside the app, besides `http` and `https`. */
  schemes?: readonly string[];
  /** Returns what to tell the user if it didn't work. */
  openExternally?: (url: URL) => Promise<Message | undefined> | void;
  /** False if there is no share sheet here. */
  share?: (shared: Shared) => Promise<boolean>;
  /** False if it didn't work. */
  copy?: (text: string) => Promise<boolean>;
  /** Opens a page for signing in. Without an address, waits for the one that `save` told about. */
  signIn?: (url?: URL) => Promise<SignInResult>;
  /** Whether there is no server. Then nothing is asked, and no screen opens. */
  isPreview?: boolean;
  /** Told what happens, for the app's own analytics. */
  onEvent?: (event: HyperEvent) => void;
  /** Lets the user feel or hear something. */
  signal?: (signal: Signal) => void;
  /** Finds out where the user is. */
  locate?: (isPrecise: boolean) => Promise<Location>;
  /** Runs after anything that a user can see has changed. */
  onChange?: () => void;
}

/** What a control gives to the system's share sheet. */
export interface Shared {
  text?: string;
  url?: string;
  /** For apps that have one, such as mail. */
  subject?: string;
}

/** A value of a form, or a file until it has been uploaded to the address in `upload`. */
interface Part {
  name: string;
  value: string | File;
  upload?: string;
  uid: number;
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
  /**
   * What stays beside the tabs. Its elements are drawn as those of a screen, but it is not one: it is in no
   * layer, and what its controls open, close or say is about the visible screen.
   */
  accessory?: Screen;
  /** Says why there is no shell, in the words of the app at that moment. */
  shellError?: () => string;
  selectedTab = "";
  /** The latest thing to tell the user briefly. Each one is a new object. */
  message?: Message;

  /** What the server has changed about the app's own theme. A new object each time. */
  theme: ServerTheme = new Map();

  private options: AppOptions;
  private schemes: Schemes;
  private saved?: string;
  /** What the server calls the files that were uploaded, until their form is saved. */
  private references = new WeakMap<File, string>();
  private signingIn?: SignIn;
  /** An address to open, until the server has answered it with something else than a way to sign in. */
  private link?: { url: URL; isRefused: boolean };
  private delays = new Map<number, ReturnType<typeof setTimeout>>();
  private changes = new Map<number, number>();
  /** The last suggestion with a request that the user chose, by the `uid` of its field. */
  private choices = new Map<number, HyperElement>();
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
  /** How many themes were asked for. */
  private themeCount = 0;
  /** The last screen that `onEvent` was told about. */
  private shown?: Screen;

  constructor(options: AppOptions) {
    this.options = options;
    this.schemes = new Schemes(options.schemes);
  }

  stop() {
    for (const delay of this.delays.values()) clearTimeout(delay);
    this.options = { ...this.options, onChange: undefined, onEvent: undefined };
  }

  /** What the client itself says, in the words that the app has now. */
  get words(): Words {
    return wordsOf(this.options.words);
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

  // What the app is told

  private tell(event: HyperEvent) {
    const { onEvent } = this.options;
    // On its own, so that a mistake in there stops nothing here.
    if (onEvent) queueMicrotask(() => onEvent({ ...event, url: withoutQuery(event.url) }));
  }

  /** Tells about the visible screen once it has something to show, and again after another one did. */
  private tellShown() {
    const screen = this.visibleScreen;
    if (!screen?.content || screen === this.shown) return;
    this.shown = screen;
    this.tell({ kind: "screen", url: screen.url, status: screen.status });
  }

  private tellUsed(element: HyperElement, control: HyperElement, screen: Screen) {
    const { method, address } = control.request ?? {};
    const url = (address !== undefined && URL.parse(address, screen.url)) || this.under(screen).url;
    this.tell({ kind: "control", url, method, id: element.id });
  }

  /** For an answer that says it is fine but isn't. */
  private unusable<Failure extends Error>({ url, status }: Response, error: Failure) {
    if (status < 400) this.tell({ kind: "failure", url, status });
    return error;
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
  /** The visible screen for the accessory, or else the screen itself. */
  private under(screen: Screen) {
    return (screen === this.accessory && this.visibleScreen) || screen;
  }
  /** Undefined once the screen has been closed. */
  private layerOf(of: Screen) {
    const screen = this.under(of);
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
    if (!this.themeCount) this.showSavedTheme();
    this.changed();
    try {
      const response = await this.send("GET", this.options.home, "app");
      const root = this.document(response);
      if (root.tag !== "app") throw this.unusable(response, new ProtocolError(`${this.options.home} did not answer with an <app>.`));
      // With an error, it is not the app that was saved, but a way to sign in.
      this.build(root, response, response.status < 400 ? this.readSaved() : undefined);
      await this.settle();
    } catch (error) {
      this.shellError = this.explain(error);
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
    const ids = new Set<string>();
    this.tabs = shell.children.filter((child) => child.tag === "tab").flatMap((element) => {
      const url = this.resolve(element.get("href"), base);
      if (!element.id || !url) {
        this.log("A <tab> needs an id and an href on this server.");
        return [];
      }
      if (ids.has(element.id)) {
        this.log(`Two tabs have the id ${element.id}, so only the first is shown.`);
        return [];
      }
      ids.add(element.id);
      return [{ id: element.id, url, element, layer: layer(url, element.id, element.get("title")) }];
    });
    const accessory = shell.children.find((child) => child.tag === "accessory");
    this.accessory = accessory && new Screen(base);
    if (this.accessory) this.accessory.content = accessory;
    this.selectedTab = (this.tabs.find((tab) => tab.id === restoring?.tab) ?? this.tabs[0])?.id ?? "";
    const start = this.resolve(shell.get("start"), base);
    // The server has the last word on who may see an address, so it is asked once, whoever is signed in.
    if (this.link && (status < 400 || !this.link.isRefused)) this.follow(this.link.url);
    else if (start && !this.link && !restoring) this.follow(start);
    this.pushTo = this.resolve(shell.get("push"), base);
    this.pushToken = undefined;
    this.refreshPush();
    this.findTheme(this.resolve(shell.get("theme"), base));
    this.changed();
    if (isJson(waiting)) void this.signIn({ callback: String(waiting.callback), state: String(waiting.state) });
  }

  // The theme

  /** Fetches the theme at `url` behind what shows. Undefined goes back to the app's own. */
  private findTheme(url: URL | undefined) {
    const count = ++this.themeCount;
    if (url) return void this.loadTheme(url, count).catch((error) => this.log(`No new theme: ${error}`));
    this.theme = new Map();
    this.options.themeStorage?.write(undefined);
  }

  /** If anything is wrong with the answer, the last theme stays. */
  private async loadTheme(url: URL, count: number) {
    const response = await this.send("GET", url, "theme");
    // Another shell may have come in the meantime, for another user.
    if (count !== this.themeCount) return;
    if (response.status !== 200) throw new Error(`Status ${response.status}`);
    const root = this.document(response);
    if (root.tag !== "theme") throw this.unusable(response, new ProtocolError(`${url} did not answer with a <theme>.`));
    this.theme = parseTheme(root);
    this.options.themeStorage?.write(response.body);
    this.changed();
  }

  private showSavedTheme() {
    const saved = this.options.themeStorage?.read();
    if (!saved) return;
    try {
      this.theme = parseTheme(HyperElement.parse(saved));
    } catch (error) {
      this.log(error);
    }
  }

  /** Shows the screen at an address: in the tab that starts there, or on top of the closest one. */
  private follow(link: URL) {
    const place = this.placeOf(link);
    if (!place) return (this.link = undefined);
    const { tab, layer, isRoot } = place;
    if (tab) this.selectedTab = tab.id;
    if (isRoot) {
      layer.path = [];
      layer.presented = undefined;
    } else if (!isSame(layer.top.visibleScreen.url, link)) {
      const screen = new Screen(link);
      screen.isLinked = true;
      layer.top.path = [...layer.top.path, screen];
    }
  }

  /** Where a link opens, and whether that is the first screen there. Undefined for the app itself. */
  private placeOf(link: URL) {
    if (isSame(link, this.options.home)) return;
    const closeness = ({ url }: AppTab) =>
      isSame(url, link) ? Infinity : link.pathname.startsWith(url.pathname.replace(/\/?$/, "/")) ? url.pathname.length : 0;
    const selected = this.tabs.find((tab) => tab.id === this.selectedTab);
    const tab = this.tabs.reduce((best, tab) => (best && closeness(best) >= closeness(tab) ? best : tab), selected);
    const layer = this.single ?? tab?.layer;
    return layer && { tab, layer, isRoot: isSame(tab?.url ?? layer.root.url, link) };
  }

  /** Opens a link from outside the app. False if it leads to another server. */
  async openLink(address: string): Promise<boolean> {
    const url = this.resolve(address, this.options.home);
    if (!url || url.username || url.password) {
      this.log(`Not a link to this server: ${address}`);
      return false;
    }
    url.hash = "";
    // If there is nothing yet, it opens with the shell.
    if (!this.baseLayers.length) {
      this.link = { url, isRefused: false };
      return true;
    }
    const place = this.placeOf(url);
    const closing = place?.isRoot ? place.layer.stack.flatMap((layer) => layer.screens).slice(1) : [];
    await this.askToLeave(closing, () => {
      this.link = { url, isRefused: false };
      this.navigate(() => this.follow(url));
      // Also if it was there already, since something may have happened to it.
      if (this.link && this.visibleScreen) this.visibleScreen.isStale = true;
    });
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
    this.tellShown();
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
      if (root.tag !== "screen") {
        throw this.unusable(response, new ProtocolError(`${screen.url} answered with <${root.tag}>, not a <screen>.`));
      }
      if (isRefresh && response.status >= 400) throw new Error(`Status ${response.status}`);
      screen.url = response.url;
      if (screen.isLinked && !isRefresh) this.move(screen, root.get("tab"));
      this.display(root, screen, response, start, true);
      // Something changed on the way here.
      if (screen.isStale && screen === this.visibleScreen) return await this.load(screen);
      // The screen lists everything, but the user is still searching.
      const search = root.first((element) => element.tag === "search");
      if (search && screen.drafts.get(search.uid)) await this.perform(search, screen, true, true);
    } catch (error) {
      if (load !== screen.latestLoad) return;
      const failure = this.explain(error);
      if (!isRefresh) {
        screen.phase = "failed";
        screen.failure = failure;
      } else if (isOutage(error)) {
        screen.outdatedSince = screen.loadedAt;
        screen.isStale = true;
      }
      this.changed();
    }
  }

  /** Shows markup that came from no server, which is a `<screen>` or what one can hold. */
  preview(markup: string) {
    const root = HyperElement.parse(`<screen>${markup}</screen>`);
    const { home } = this.options;
    const screen = new Screen(home);
    this.single = new Layer(screen);
    const shown = root.children[0]?.tag === "screen" ? root.children[0] : root;
    this.display(shown, screen, { status: 200, url: home, headers: new Headers(), body: "" }, this.changeCount, true);
  }

  /** `start` is the `changeCount` when the request was sent. `isLoad` keeps what the user has typed. */
  private display(root: HyperElement, screen: Screen, response: Response, start: number, isLoad: boolean) {
    const typed = new Map<string, string>();
    const files = this.filesOn(screen);
    if (!screen.content) {
      for (const [key, value] of Object.entries(screen.restoredInput)) typed.set(key, value);
      screen.restoredInput = {};
      screen.edited = new Set(typed.keys());
    } else if (isLoad) {
      for (const { element, key } of this.fields(screen.content)) {
        const draft = screen.drafts.get(element.uid);
        if (draft !== undefined && !this.isSaved(element)) typed.set(key, draft);
      }
    }
    screen.drafts = new Map();
    if (isLoad) [screen.loadedInput, screen.savedInput] = [{}, {}];
    for (const { element, key } of this.fields(root)) {
      const draft = typed.get(key);
      if (draft !== undefined) screen.drafts.set(element.uid, draft);
      if (isLoad) screen.loadedInput[key] = this.initialValue(element);
    }
    screen.content = root;
    this.track(screen);
    this.keepFiles(new Map([...files].filter(([key]) => typed.has(key))), screen);
    screen.groups = quotedList(response.headers.get("cache-groups"));
    screen.isStale = this.expiry > start || [...screen.groups].some((group) => (this.changedGroups.get(group) ?? 0) > start);
    screen.loadedAt = new Date();
    screen.outdatedSince = undefined;
    screen.phase = "loaded";
    screen.status = response.status;
    if (isLoad) this.tellShown();
    this.changed();
  }

  /** An input that saves itself has nothing to keep once the server has answered. */
  private isSaved(input: HyperElement) {
    return this.savesItself(input) && !this.delays.has(input.uid) && !this.changes.has(input.uid);
  }

  private savesItself(input: HyperElement) {
    return (input.request?.method ?? "GET") !== "GET" && input.get("include") !== "form";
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
      if (this.savesItself(element) || element.get("kind") === "password") continue;
      if (element.tag === "hidden" || element.tag === "file-field") continue;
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

  /** The screens that `go` would close. */
  closedAt({ tab, layers }: Place) {
    const base = this.tabs.find(({ id }) => id === tab)?.layer ?? this.single;
    const stay = new Set(layers.flatMap(({ screens }) => screens.map(({ key }) => key)));
    return base ? base.stack.flatMap((layer) => layer.screens).filter((screen) => screen !== base.root && !stay.has(screen.key)) : [];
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
    if (this.isDisabled(element, screen)) return;
    const control = this.guarded(element, screen);
    if (!control.question || this.options.isPreview) return this.perform(element, screen);
    this.under(screen).confirming = control;
    this.changed();
  }

  /** Whether an element is off now, which an update may have changed since it was drawn. */
  private isDisabled(element: HyperElement, screen: Screen) {
    return (screen.content?.first(({ uid }) => uid === element.uid) ?? element).isDisabled;
  }

  /** Stores what the user entered, and runs the input's control if it has one, after `delay` ms. */
  enter(value: string, element: HyperElement, screen: Screen, delay = 0) {
    if (this.isDisabled(element, screen) || screen.drafts.get(element.uid) === value) return;
    const key = this.keyOf(element, screen);
    if (key !== undefined) screen.edited.add(key);
    screen.drafts.set(element.uid, value);
    this.changed();
    const { trigger } = element;
    if (element.request && (trigger === undefined || trigger === "change")) this.schedule(element, screen, delay);
    const form = this.formFor("", element, screen);
    if (form?.request && form.trigger === "change") this.schedule(form, screen, delay);
  }

  /**
   * Stores the file that the user chose, unless it is too large. Undefined takes it away again.
   * An image is made smaller first if it has to be.
   */
  pick(file: File | undefined, element: HyperElement, screen: Screen) {
    if (this.isDisabled(element, screen)) return;
    const key = this.keyOf(element, screen);
    if (key !== undefined) screen.shrinking.delete(key);
    const pixels = Number(element.get("max-pixels"));
    if (!file || key === undefined || !(pixels > 0) || !canShrink(file)) return void this.store(file, element, screen);
    const task: Promise<boolean> = Promise.resolve(this.options.shrink?.(file, pixels)).then((smaller = file) => {
      // The user has chosen again meanwhile.
      if (screen.shrinking.get(key) !== task) return true;
      screen.shrinking.delete(key);
      // An answer may have replaced the input.
      const field = screen.content && this.fields(screen.content).find((field) => field.key === key);
      return !field || this.store(smaller, field.element, screen);
    });
    screen.shrinking.set(key, task);
  }

  /** False if the file is too large. */
  private store(file: File | undefined, element: HyperElement, screen: Screen): boolean {
    const limit = Number(element.get("max-size") || Infinity);
    if (file && file.size > limit) {
      this.under(screen).errorMessage = this.words.fileTooLarge(sizeText(limit, this.words));
      this.changed();
      return false;
    }
    // Another file can have the same name.
    screen.drafts.delete(element.uid);
    screen.files.delete(element.uid);
    if (file) screen.files.set(element.uid, file);
    this.enter(file?.name ?? this.initialValue(element), element, screen);
    return true;
  }

  /** Runs an input's or a form's control after a change, unless another one follows within `delay` ms. */
  private schedule(element: HyperElement, screen: Screen, delay: number) {
    const key = this.keyOf(element, screen);
    clearTimeout(this.delays.get(element.uid));
    this.delays.set(element.uid, setTimeout(() => {
      this.delays.delete(element.uid);
      const current = this.current(element, key, screen);
      // The new one may have been changed too, and then has a delay of its own.
      if (current && !this.delays.has(current.uid)) void this.perform(current, screen, true);
    }, delay));
  }

  private keyOf(element: HyperElement, screen: Screen) {
    if (element.tag === "form") return element.id ?? "form";
    return screen.content && this.fields(screen.content).find((field) => field.element.uid === element.uid)?.key;
  }

  /** What stands for an element now, if it sends a form that an answer has replaced meanwhile. */
  private current(element: HyperElement, key: string | undefined, screen: Screen) {
    const isForm = element.tag === "form";
    if (!isForm && element.get("include") !== "form") return element;
    const same = screen.content?.first(({ uid }) => uid === element.uid);
    if (same || !screen.content) return same;
    if (isForm) return screen.content.first((each) => each.tag === "form" && (each.id ?? "form") === key);
    return this.fields(screen.content).find((field) => field.key === key)?.element;
  }

  /** Drops a request that something newer has made pointless, such as sending the form that changed. */
  private forgetChange(element: HyperElement, screen: Screen) {
    clearTimeout(this.delays.get(element.uid));
    this.delays.delete(element.uid);
    const change = this.changes.get(element.uid);
    if (change === undefined) return;
    this.changes.set(element.uid, change + 1);
    screen.busy.delete(element.uid);
  }

  /** Stores a suggestion that the user chose, and runs its control if it has one. */
  choose(option: Option, element: HyperElement, screen: Screen) {
    if (this.isDisabled(element, screen)) return;
    const older = this.choices.get(element.uid);
    if (older) this.forgetChange(older, screen);
    this.choices.delete(element.uid);
    this.fillIn(option.value, element, screen);
    const control = controlOf(element, option);
    if (!control) return;
    this.choices.set(element.uid, control);
    this.schedule(control, screen, 0);
  }

  /** Stores a suggestion. That is no reason to ask for more of them. */
  fillIn(value: string, element: HyperElement, screen: Screen) {
    if (this.isDisabled(element, screen)) return;
    if (!fetchesSuggestions(element)) return this.enter(value, element, screen);
    clearTimeout(this.delays.get(element.uid));
    this.delays.delete(element.uid);
    const key = this.keyOf(element, screen);
    if (key !== undefined) screen.edited.add(key);
    screen.drafts.set(element.uid, value);
    this.changed();
    const form = this.formFor("", element, screen);
    if (form?.request && form.trigger === "change") this.schedule(form, screen, 0);
  }

  async appear(element: HyperElement, screen: Screen) {
    // It counts once it is no longer disabled.
    if (screen.appeared.has(element.uid) || this.isDisabled(element, screen)) return;
    screen.appeared.add(element.uid);
    await this.perform(element, screen);
  }

  /** One round of `trigger="every 5s"`. */
  async poll(element: HyperElement, screen: Screen) {
    if (this.under(screen) === this.visibleScreen) await this.perform(element, screen);
  }

  // Controls that wait for their time

  private track(screen: Screen) {
    track(screen.timers, screen.content, Date.now(), this.options.isKnown ?? (() => false));
  }

  /** How many milliseconds until something on a screen is due. Undefined if nothing is, or if the user doesn't see the screen. */
  untilDue(screen: Screen): number | undefined {
    return screen === this.visibleScreen ? untilDue(screen.timers, Date.now()) : undefined;
  }

  /** Runs what is due on a screen. */
  async runDue(screen: Screen) {
    if (screen !== this.visibleScreen) return;
    const due = takeDue(screen.timers, Date.now()).map((uid) => screen.content?.first((element) => element.uid === uid));
    await Promise.all(due.map((element) => element && this.perform(element, screen, false, true)));
  }

  // These change at once. The promise ends when the screen they reveal is up to date.

  select(tab: string) {
    if (this.tabs.some(({ id }) => id === tab)) this.navigate(() => (this.selectedTab = tab));
    return this.settle();
  }

  setPath(path: readonly Screen[], layer: Layer) {
    return this.askToLeave(layer.path.filter((screen) => !path.includes(screen)), () => this.navigate(() => (layer.path = path)));
  }

  /** Closes the sheet over a layer. */
  dismiss(over: Layer) {
    const closing = over.presented?.stack.flatMap((layer) => layer.screens) ?? [];
    return this.askToLeave(closing, () => this.navigate(() => (over.presented = undefined)));
  }

  // Unsaved changes

  /** The question of a form with changes that would be lost with these screens. */
  guard(closing: readonly Screen[]): string | undefined {
    for (const screen of closing.toReversed()) {
      const form = screen.content?.first((each) =>
        each.tag === "form" && !!each.get("guard") && this.fields(each).some(({ element, key }) =>
          screen.edited.has(key) && !this.savesItself(element)
          && this.value(element, screen) !== (screen.savedInput[key] ?? screen.loadedInput[key] ?? this.initialValue(element))));
      if (form) return form.get("guard");
    }
  }

  /** A control with a `guard` asks what the forms that it may close ask, unless it has a question of its own. */
  private guarded(element: HyperElement, screen: Screen) {
    if (!element.guard || element.question) return element;
    const confirm = this.guard([this.under(screen), ...this.closedBy(element.guard, screen)]);
    if (confirm === undefined) return element;
    return element.with({ attributes: { ...element.attributes, confirm, "confirm-label": this.words.discard, role: "destructive" } });
  }

  /** Whether leaving the page would lose something. */
  get isGuarded() {
    return this.guard(this.liveScreens) !== undefined;
  }

  /** Closes screens for the user, who is asked first if that loses anything. */
  askToLeave(closing: readonly Screen[], go: () => void): Promise<void> {
    const question = this.guard(closing);
    const screen = this.visibleScreen;
    if (question === undefined || !screen) {
      go();
      return this.settle();
    }
    const button = HyperElement.parse('<button role="destructive"/>');
    screen.leaving = { uid: button.uid, go };
    screen.confirming = button.with({ attributes: { ...button.attributes, label: this.words.discard, confirm: question } });
    this.changed();
    return Promise.resolve();
  }

  /** A form that was sent has nothing left to lose, except what the user changed since. */
  private markSaved(form: HyperElement, sent: Map<string, string>, screen: Screen) {
    for (const { element, key } of this.fields(form)) {
      const value = this.value(element, screen);
      if (value !== sent.get(key)) continue;
      screen.edited.delete(key);
      screen.savedInput[key] = value;
    }
  }

  // Running a control

  /** `isAutomatic` when it was not the user who did it. */
  async perform(
    element: HyperElement, screen: Screen, replacesEarlier = false,
    isAutomatic = element.trigger === "appear" || typeof element.trigger === "number",
  ): Promise<void> {
    if (element.uid === screen.leaving?.uid) {
      const { go } = screen.leaving;
      screen.leaving = undefined;
      go();
      return this.settle();
    }
    // Its question was on the visible screen.
    if (this.accessory?.content?.first(({ uid }) => uid === element.uid)) screen = this.accessory;
    if (this.isDisabled(element, screen)) return;
    const tellUsed = (control = element) => {
      if (!isAutomatic) this.tellUsed(element, control, screen);
    };
    if (element.close) {
      const scope = element.close;
      // Someone who has just answered its own question is not asked another.
      const closing = !element.question ? this.closedBy(scope, screen) : [];
      return this.askToLeave(closing, () => {
        tellUsed();
        this.close(scope, screen);
      });
    }
    if (element.isHandedOver || element.asksForPush) tellUsed();
    if (element.isShared) return this.share(element, screen);
    const text = element.get("copy");
    if (text !== undefined) return this.copy(text);
    if (element.asksForPush) return this.askForPush(element, screen);

    let control = element;
    /** What has the values. */
    let source = element;
    const id = element.get("submit");
    if (id !== undefined) {
      const form = this.formFor(id, element, screen);
      if (!form) return this.log(`No form to submit: ${id}`);
      if (form.isDisabled) return;
      this.forgetChange(form, screen);
      source = form;
      if (!element.request) control = form;
    } else if (element.get("include") === "form") source = this.formFor("", element, screen) ?? element;
    if (!control.request) return;
    const { method, address } = control.request;

    if (control.isSignIn || control.open === "browser") tellUsed(control);
    if (control.isSignIn) return this.startSignIn(address, control.get("callback"), screen);
    if (control.open === "browser") return this.leave(address, screen.url);
    const url = this.resolve(address, screen.url);
    if (!url) return this.log(`Not on this server: ${address}`);

    // While a form is filled in, the names of its files are enough.
    const withFiles = method !== "GET" && !(replacesEarlier && source.tag === "form")
      ? this.sentFields(source).filter(({ element }) => element.tag === "file-field") : [];
    const task = withFiles.map(({ key }) => screen.shrinking.get(key)).find(Boolean);
    if (task) return (await task) ? this.perform(element, screen, replacesEarlier, isAutomatic) : undefined;

    const values = this.submitted(source, screen).toString();
    if (method === "GET" && values) {
      url.hash = "";
      url.search += (url.search ? "&" : "?") + values;
    }

    const opensScreen = method === "GET" && (control.open || (control.get("target") === undefined && control.tag !== "option"));
    const place = locationAsked(element);
    const reminds = element.get("remind") !== undefined;
    if ((place || reminds) && (opensScreen || !isRunByHand(element))) {
      return this.log("Only a control that the user runs, and that opens no screen with its request, can have `ask` or `remind`.");
    }
    if (opensScreen) {
      // A second tap while the first is still animating.
      if (this.under(screen) !== this.visibleScreen) return;
      tellUsed(control);
      return this.open(url, control.open ?? "push", screen, element.get("loading-title"));
    }

    // One that selects itself is never busy, so that the last of several taps counts.
    const guess = element.selectsItself && !replacesEarlier ? screen.guesses.start(screen.content?.first(({ uid }) => uid === element.uid) ?? element) : undefined;
    if (!guess && !replacesEarlier && screen.busy.has(element.uid)) return;
    tellUsed(control);
    // A replaced request is ignored when its answer arrives.
    const change = (this.changes.get(element.uid) ?? 0) + 1;
    const isLatest = (isSuccess = true) => (guess ? screen.guesses.counts(guess, isSuccess) : change === this.changes.get(element.uid));
    if (!guess) {
      this.changes.set(element.uid, change);
      screen.busy.add(element.uid);
    }
    this.changed();
    // The server gets one change after the other, so that it ends with the last too.
    if (guess && method !== "GET") await guess.turn;
    const start = this.changeCount;
    const sent = this.entered(screen);
    try {
      const headers: Record<string, string> = {};
      // A page that is closed can't remind anyone.
      if (reminds) headers["Hyper-Reminder"] = "unavailable";
      if (place) {
        const isPrecise = place === "precise";
        headers["Hyper-Location"] = locationHeader((await this.options.locate?.(isPrecise)) ?? "unavailable", isPrecise);
        // Closed while the browser was asking.
        if (!isLatest() || !this.layerOf(screen)) return;
      }
      const parts = withFiles.length ? this.parts(source, screen) : [];
      const files = parts.flatMap(({ value }) => (typeof value === "string" ? [] : [value]));
      if (parts.some(({ upload }) => upload)) {
        const answer = await this.upload(parts, screen);
        if (answer) {
          if (isLatest()) await this.apply(answer, method, start, control, screen);
          return;
        }
        // Closed or changed while the files were on their way.
        if (!isLatest() || !this.layerOf(screen)) return;
      }
      const isMultipart = withFiles.some(({ element }) => !element.get("upload"));
      const body = method === "GET" ? undefined : isMultipart ? multipart(parts) : withFiles.length ? encoded(parts) : values;
      const response = await this.send(method, url, "fragment", body, (sent) => {
        for (const { value, uid } of parts) if (typeof value !== "string") screen.progress.set(uid, sent);
        this.changed();
      }, headers);
      if (response.status < 400) for (const file of files) this.references.delete(file);
      if (id !== undefined && method !== "GET" && response.status < 400) this.markSaved(source, sent, screen);
      if (!isLatest(response.status < 400)) return;
      if (guess) {
        if (response.status < 400 && screen.content) screen.content = screen.guesses.confirm(guess, screen.content);
        screen.guesses.end(guess);
      }
      await this.apply(response, method, start, control, screen, replacesEarlier ? sent : undefined);
      if (response.headers.get("hyper-ask") === "push" && this.visibleScreen) {
        await this.askForPush(HyperElement.parse("<button/>"), this.visibleScreen);
      }
    } catch (error) {
      const message = this.describe(error);
      // A failed poll will try again by itself, and suggestions only help.
      if (isLatest(false) && typeof control.trigger !== "number" && !fetchesSuggestions(control)) this.under(screen).errorMessage = message;
    } finally {
      if (guess) screen.guesses.end(guess);
      else if (isLatest()) {
        this.changes.delete(element.uid);
        screen.busy.delete(element.uid);
      }
      for (const { element } of withFiles) screen.progress.delete(element.uid);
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
      this.under(screen).errorMessage = this.describe(error);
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

  /** `sent` is what the inputs held, if a change sent the request. */
  private async apply(
    response: Response, method: string, sentAt: number, control: HyperElement, screen: Screen, sent?: Map<string, string>,
  ) {
    const succeeded = response.status < 400;
    const updates: HyperElement[] = [];
    const content: HyperElement[] = [];
    let newScreen: HyperElement | undefined;
    const message = parseMessage(response.headers.get("nav-message"));
    let isNothing = false;
    const files = succeeded && !sent ? new Map<string, File>() : this.filesOn(screen);

    const signal = parseSignal(response.headers);
    if (signal) this.options.signal?.(signal);

    if (response.status === 413 && !isMarkup(response)) throw new TooLargeError("Status 413");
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

    const typed = sent && this.typedSince(sent, screen);

    // 1. The control's own target, then out-of-band updates.
    const style = parseSwap(control.get("swap")) ?? "outer";
    const target = parseTarget(control.get("target"), control);
    if (target && (content.length || (style === "delete" && succeeded) || (style === "inner" && method === "GET" && succeeded && isNothing))) {
      const swapped = screen.content?.swap(target, style, content);
      if (swapped) screen.content = swapped;
      else this.log(`No target ${control.get("target")} on ${screen.url}`);
    }
    for (const update of updates) this.applyEverywhere(update, typed?.newer);
    for (const each of new Set([screen, ...this.liveScreens])) this.track(each);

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
      const destination = (control.open && this.make(control.open, screen, response.url)) ?? this.under(screen);
      this.display(newScreen, destination, response, start, false);
    }

    if (typed) this.keep(typed, screen);
    this.keepFiles(files, screen);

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

  /** `newer` are the inputs that the user has changed since the request. They keep that. */
  private applyEverywhere(update: HyperElement, newer?: Set<number>) {
    const setsValue = !update.children.length && update.get("swap") === undefined && update.get("value") !== undefined;
    const target = setsValue ? parseTarget(update.get("target"), update) : undefined;
    for (const screen of [...this.liveScreens, ...(this.accessory ? [this.accessory] : [])]) {
      const input = target && screen.content?.first(target);
      if (input && input.tag !== "file-field" && !newer?.has(input.uid)) screen.drafts.delete(input.uid);
      screen.content = screen.content?.apply(update) ?? screen.content;
    }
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
    if (result === "failed") return this.say({ text: this.words.signInNotOpened, tone: "danger" });
    const address = answerAddress(signIn, result);
    // Someone else's link, which could sign this user in to their account.
    if (!address) return this.say({ text: this.words.signInFailed, tone: "danger" });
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

  private async share(element: HyperElement, screen: Screen) {
    const text = element.get("share");
    const address = element.get("share-url");
    const url = address === undefined ? undefined : new Schemes().resolve(address, screen.url)?.href;
    if (address !== undefined && !url) this.log(`Not an address to share: ${address}`);
    if (text === undefined && !url) return;
    if (await this.options.share?.({ text, url, subject: element.get("share-subject") })) return;
    await this.copy([text, url].filter((part) => part !== undefined).join("\n"));
  }

  private async copy(text: string) {
    const isCopied = await this.options.copy?.(text);
    this.say({ text: isCopied ? this.words.copied : this.words.notCopied });
  }

  private async leave(address: string, base: URL) {
    const url = this.external(address, base);
    if (url) this.say((await this.options.openExternally?.(url)) || undefined);
    else if (this.options.isDebug) this.log(`Not an allowed scheme: ${address}`);
  }

  private async open(url: URL, style: OpenStyle, from: Screen, title?: string) {
    if (this.options.isPreview) return void (await this.send("GET", url, "screen"));
    const destination = this.make(style, from, url, title);
    if (destination) await this.load(destination);
  }

  /** Makes room for a screen that opens from another one. Undefined if that one has closed. */
  private make(style: OpenStyle, opener: Screen, url: URL, title?: string): Screen | undefined {
    const from = this.under(opener);
    const layer = this.layerOf(from);
    if (!layer || style === "browser") return;
    if (style === "replace") {
      from.url = url;
      from.content = undefined;
      from.loadingTitle = title ?? "";
      if (from === this.shown) this.shown = undefined;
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

  /** The screens that `close` would close. */
  private closedBy(scope: CloseScope, closer: Screen): Screen[] {
    const from = this.under(closer);
    const layer = this.layerOf(from);
    if (!layer) return [];
    const all = (layers: Layer[]) => layers.flatMap((each) => each.screens);
    if (scope === "root") return all(this.baseLayers.find((base) => base.stack.includes(layer))!.stack).slice(1);
    const index = layer.path.indexOf(from);
    const linked = layer.path.findIndex((screen) => screen.isLinked);
    const first = scope === "screen" ? index : !layer.parent && linked <= index ? linked : -1;
    if (first >= 0) return [...layer.path.slice(first), ...all(layer.stack.slice(1))];
    return layer.parent ? all(layer.stack) : [];
  }

  private close(scope: CloseScope, closer: Screen, isDone = false) {
    const from = this.under(closer);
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
    return normalized(element, screen.drafts.get(element.uid) ?? this.initialValue(element));
  }
  private initialValue(element: HyperElement) {
    return normalized(element, element.get("value") ?? this.options.inputs.get(element.tag)?.(element) ?? "");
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

  /** Those with a value to send. As in HTML, a disabled input has none. */
  private sentFields(control: HyperElement) {
    return this.fields(control).filter(({ element }) => !element.isDisabled);
  }

  private entered(screen: Screen) {
    return new Map((screen.content ? this.fields(screen.content) : []).map(({ element, key }) => [key, this.value(element, screen)]));
  }

  /** Input that an answer must not replace: what is newer than the request, and passwords, which no answer repeats. */
  private typedSince(sent: Map<string, string>, screen: Screen) {
    const inputs = screen.content ? this.fields(screen.content) : [];
    const uids = new Set(inputs.map(({ element }) => element.uid));
    const newer = new Set<number>();
    const values = new Map<string, { value: string; isNewer: boolean }>();
    for (const { element, key } of inputs) {
      const value = this.value(element, screen);
      const isNewer = value !== sent.get(key);
      if (isNewer) newer.add(element.uid);
      if (isNewer || element.get("kind") === "password") values.set(key, { value, isNewer });
    }
    return { uids, newer, values };
  }

  private keep({ uids, values }: ReturnType<HyperApp["typedSince"]>, screen: Screen) {
    for (const { element, key } of screen.content ? this.fields(screen.content) : []) {
      const typed = values.get(key);
      if (!typed || uids.has(element.uid) || element.tag === "hidden") continue;
      if (typed.isNewer || element.get("value") === undefined) screen.drafts.set(element.uid, typed.value);
    }
  }

  private filesOn(screen: Screen) {
    const fields = screen.content && screen.files.size ? this.fields(screen.content) : [];
    return new Map(fields.flatMap(({ element, key }) => {
      const file = screen.files.get(element.uid);
      return file ? [[key, file] as const] : [];
    }));
  }

  /** No answer brings a file back, so it stays chosen when markup replaces its input. */
  private keepFiles(files: Map<string, File>, screen: Screen) {
    const old = screen.files;
    screen.files = new Map();
    for (const { element, key } of screen.content && (old.size || files.size) ? this.fields(screen.content) : []) {
      const file = old.get(element.uid) ?? files.get(key);
      if (!file || element.tag !== "file-field") continue;
      screen.files.set(element.uid, file);
      screen.drafts.set(element.uid, file.name);
    }
  }

  private parts(control: HyperElement, screen: Screen): Part[] {
    return this.sentFields(control).flatMap(({ element, name }): Part[] => {
      const { uid } = element;
      if (element.tag !== "file-field") return sentBy(element, name, this.value(element, screen)).map(([name, value]) => ({ name, value, uid }));
      const file = screen.files.get(uid);
      return file ? [{ name, value: file, upload: element.get("upload"), uid }] : [];
    });
  }

  /**
   * Sends files to where the server wants them, and puts what it calls them in their place.
   * Returns the server's answer if that is something else, such as an error in the form.
   */
  private async upload(parts: Part[], screen: Screen): Promise<Response | undefined> {
    for (const part of parts) {
      const { value: file, upload: address, uid } = part;
      if (typeof file === "string" || !address) continue;
      let reference = this.references.get(file);
      if (reference === undefined) {
        const url = this.resolve(address, screen.url);
        if (!url) throw new UploadError(`Not on this server: ${address}`);
        const about = new URLSearchParams({ name: file.name, type: typeOf(file), size: String(file.size) });
        const response = await this.send("POST", url, "upload", about.toString());
        if (!response.body) throw new UploadError(`Status ${response.status}`);
        const root = this.document(response);
        if (root.tag !== "upload") return response;
        const { reference: name, ...target } = parseUpload(root, response.url, file);
        const status = await (this.options.uploader ?? uploadFile)({
          ...target, file,
          onProgress: (sent) => {
            screen.progress.set(uid, sent);
            this.changed();
          },
        }).catch((cause: unknown) => {
          this.tell({ kind: "failure", url: target.url, method: "PUT" });
          throw new UploadError("Not uploaded", { cause });
        });
        if (status < 200 || status > 299) {
          this.tell({ kind: "failure", url: target.url, method: "PUT", status });
          throw new UploadError(`Status ${status}`);
        }
        this.references.set(file, (reference = name));
      }
      part.value = reference;
    }
  }

  private submitted(control: HyperElement, screen: Screen) {
    const fields = this.sentFields(control.tag === "form" ? control : control.with({ children: [] }));
    return new URLSearchParams(fields.flatMap(({ element, name }) => sentBy(element, name, this.value(element, screen))));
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
      return id !== undefined && !element.isDisabled && this.formFor(id, element, screen)?.uid === form.uid;
    });
    if (button) void this.tap(button, screen);
  }

  // Requests

  /** Undefined for anything outside the app's own origin. */
  resolve(address: unknown, base: URL): URL | undefined {
    const url = typeof address === "string" ? URL.parse(address, base) : null;
    return url?.origin === this.options.home.origin ? url : undefined;
  }

  private async send(
    method: string, url: URL, kind: string, body?: string | FormData, onProgress?: (sent: number) => void,
    extra: Record<string, string> = {},
  ): Promise<Response> {
    try {
      const response = await this.exchange(method, url, kind, body, onProgress, extra);
      const { status } = response;
      if (status >= 400) this.tell({ kind: "failure", url, method, status });
      return response;
    } catch (error) {
      this.tell({ kind: "failure", url, method });
      throw error;
    }
  }

  private async exchange(
    method: string, url: URL, kind: string, body: string | FormData | undefined, onProgress: ((sent: number) => void) | undefined,
    extra: Record<string, string>,
  ): Promise<Response> {
    const { transport, catalogs } = this.options;
    const send = (token?: string | null) => transport({
      method, url, body,
      ...(typeof body === "object" ? { onProgress } : {}),
      headers: {
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        Accept: mimeType,
        "Hyper-Request": kind,
        "Hyper-Platform": "web",
        "Hyper-Catalogs": catalogs.join(", "),
        ...deviceHeaders(this.options),
        ...extra,
        ...(method !== "GET" && this.pushToken && /^[!-~]+$/.test(this.pushToken) ? { "Hyper-Push-Token": this.pushToken } : {}),
        // The browser says itself where the parts of a multipart body begin.
        ...(typeof body !== "string" ? {} : { "Content-Type": "application/x-www-form-urlencoded" }),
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
  private document(response: Response) {
    const { status, body } = response;
    if (isMarkup(response)) {
      try {
        return HyperElement.parse(body);
      } catch (error) {
        throw this.unusable(response, error as Error);
      }
    }
    // A page that isn't from this server, such as a hotel's sign-in page.
    throw this.unusable(response, new (status < 400 ? OutageError : Error)(`Status ${status}, without markup`));
  }

  private describe(error: unknown) {
    return this.explain(error)();
  }
  /** The same for what stays on the page, where the words may change. */
  private explain(error: unknown) {
    this.log(error);
    return () => {
      if (error instanceof ProtocolError && this.options.isDebug) return error.message;
      if (error instanceof UnreachableError) return this.words.unreachable;
      if (error instanceof UploadError) return this.words.uploadFailed;
      if (error instanceof TooLargeError) return this.words.tooLarge;
      return this.words.somethingWrong;
    };
  }
}

const encoded = (parts: Part[]) => new URLSearchParams(parts.map(({ name, value }) => [name, String(value)])).toString();

function multipart(parts: Part[]) {
  const data = new FormData();
  for (const { name, value } of parts) data.append(name, value);
  return data;
}

const isMarkup = ({ headers }: Response) => headers.get("content-type")?.split(";")[0].trim() === mimeType;

class TooLargeError extends Error {}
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
