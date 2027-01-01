import { OpenSections } from "./open-sections.ts";
import { Guesses } from "./guesses.ts";
import type { HyperElement } from "./element.ts";
import type { Timer } from "./timers.ts";

let lastKey = 0;
/** Unlike any from before a reload, which may be in the browser's history. */
const newKey = () => `${Date.now().toString(36)}-${++lastKey}`;

/** One live screen: what the server sent, and what the user has done to it since. */
export class Screen {
  phase: "idle" | "loading" | "loaded" | "failed" = "idle";
  /** Says why loading failed, in the words of the app at that moment. */
  failure?: () => string;
  content?: HyperElement;
  /** The cache groups the server put this screen in. */
  groups = new Set<string>();
  isStale = false;
  /** Of the answer with the content. */
  status?: number;
  /** When the content arrived, and the same if the server can't be reached for anything newer. */
  loadedAt?: Date;
  outdatedSince?: Date;
  /** What the user entered, by the input's `uid`. */
  drafts = new Map<number, string>();
  /** The files the user chose, by the input's `uid`. Its draft is the file's name. */
  files = new Map<number, File>();
  /** Images that are being made smaller, by field key. False once one turns out to be too large. */
  readonly shrinking = new Map<string, Promise<boolean>>();
  /** How much of them has been sent, from 0 to 1, by the input's `uid`. */
  readonly progress = new Map<number, number>();
  /** Input from before the app was restored, by field key, until the inputs arrive. */
  restoredInput: Record<string, string> = {};
  /** What the inputs held when the screen loaded, by field key. */
  loadedInput: Record<string, string> = {};
  /** Inputs that the user has changed since the form was last saved, by field key. */
  edited = new Set<string>();
  /** What a form held when it was last sent with success since the screen loaded, by field key. */
  savedInput: Record<string, string> = {};
  /** What to do once the user agrees to lose that, and the button that says so. */
  leaving?: { uid: number; go: () => void };
  /** Controls with a request running, by `uid`. */
  readonly busy = new Set<number>();
  /** What controls with `select` show until they are answered. */
  readonly guesses = new Guesses();
  /** Elements whose `appear` has already fired, by `uid`. */
  readonly appeared = new Set<number>();
  /** Which sections the user has opened and closed. */
  readonly sections = new OpenSections();
  /** Elements that do something when their time is up, by `uid`. */
  readonly timers = new Map<number, Timer>();
  latestLoad = 0;
  /** Whether it was opened by its address, and so may stand in for a sheet. */
  isLinked = false;
  /** A control waiting for the user to answer its `confirm` question. */
  confirming?: HyperElement;
  errorMessage?: string;

  constructor(
    /** The last URL in the chain, when the server redirected. */
    public url: URL,
    /** Shown until the server's own title arrives. */
    public loadingTitle = "",
    readonly key = newKey(),
  ) {}

  get title() {
    return this.content?.get("title") ?? this.loadingTitle;
  }
}

/** A navigation stack, and the sheet on top of it, which is another layer. */
export class Layer {
  path: readonly Screen[] = [];
  presented?: Layer;

  constructor(
    readonly root: Screen,
    readonly style: "base" | "sheet" | "cover" = "base",
    readonly parent?: Layer,
  ) {}

  get screens() {
    return [this.root, ...this.path];
  }
  get top(): Layer {
    return this.presented?.top ?? this;
  }
  get visibleScreen() {
    return this.path.at(-1) ?? this.root;
  }
  /** This layer and every sheet above it. */
  get stack(): Layer[] {
    return [this, ...(this.presented?.stack ?? [])];
  }
}

export interface AppTab {
  readonly id: string;
  /** Where the server said it starts. */
  readonly url: URL;
  element: HyperElement;
  readonly layer: Layer;
}

/** Where the user is, as plain data that the browser's history can hold. */
export interface Place {
  tab: string;
  layers: { cover: boolean; screens: { key: string; url: string; title: string }[] }[];
}
