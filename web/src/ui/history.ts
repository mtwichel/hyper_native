import type { HyperApp } from "../core/app.ts";
import type { Place } from "../core/navigation.ts";

/** What the browser keeps for each entry. */
interface Entry {
  place: Place;
  /** What the entries before this one showed, oldest first. */
  trail: string[];
}

/**
 * Makes the browser's back and forward buttons work.
 *
 * Opening a screen, a sheet or another tab adds an entry. Closing one goes back to the entry from
 * before, so that the app's own back button and the browser's do the same.
 */
export class BrowserHistory {
  private entry?: Entry;
  /** Whether we asked the browser to move, and it has not done so yet. */
  private isMoving = false;
  private move = () => this.onMove();

  constructor(private app: HyperApp) {
    this.entry = read();
    addEventListener("popstate", this.move);
  }

  stop() {
    removeEventListener("popstate", this.move);
  }

  /** Whether the page was reloaded, or the user came back to it. */
  static get isReturning() {
    return read() !== undefined;
  }

  /** Call this after every change of what is on screen. */
  sync() {
    const { place } = this.app;
    if (!place || this.isMoving) return;
    const old = this.entry;
    if (!old) return this.write("replace", { place, trail: [] });
    if (name(place) === name(old.place)) {
      // A redirect or a new title may have changed the rest.
      if (JSON.stringify(place) !== JSON.stringify(old.place)) this.write("replace", { place, trail: old.trail });
      return;
    }
    if (this.isOpen(old.place)) return this.write("push", { place, trail: [...old.trail, name(old.place)].slice(-100) });
    const index = old.trail.lastIndexOf(name(place));
    if (index < 0) return this.write("replace", { place, trail: old.trail });
    this.isMoving = true;
    history.go(index - old.trail.length);
  }

  /** Whether the screen that the user saw at a place is still there, maybe under others. */
  private isOpen({ tab, layers }: Place) {
    const top = layers.at(-1)!;
    if (layers.length === 1 && top.screens.length === 1) return tab ? this.app.tabs.some(({ id }) => id === tab) : !!this.app.single;
    return this.app.isLive(top.screens.at(-1)!.key, tab);
  }

  private onMove() {
    const entry = read();
    // Not one of ours, such as a link to a part of the page.
    if (!entry) return;
    const old = this.entry;
    this.entry = entry;
    if (this.isMoving) {
      this.isMoving = false;
      return this.sync();
    }
    // A form that was sent, for example. Nobody wants to see it again.
    const isDone = entry.place.layers.some(({ screens }, index) =>
      screens.some(({ key }, position) => (index > 0 || position > 0) && this.app.isDone(key)));
    const isBack = entry.trail.length < (old?.trail.length ?? 0);
    if (isDone && (!isBack || entry.trail.length > 0)) return history.go(-1);
    const closing = isDone ? [] : this.app.closedAt(entry.place);
    if (old && this.app.guard(closing) !== undefined) {
      // The browser has moved already, and has to wait where it was for the answer.
      this.entry = old;
      const steps = old.trail.length - entry.trail.length;
      this.isMoving = steps !== 0;
      if (steps) history.go(steps);
      return void this.app.askToLeave(closing, () => this.app.go(entry.place));
    }
    if (isDone || !this.app.go(entry.place)) this.sync();
  }

  private write(how: "push" | "replace", entry: Entry) {
    this.entry = entry;
    const { url } = entry.place.layers.at(-1)!.screens.at(-1)!;
    history[how === "push" ? "pushState" : "replaceState"]({ hyper: entry }, "", url);
  }
}

const read = () => (history.state as { hyper?: Entry } | null)?.hyper;

/** The same for the same screens, except for a tab's first one, which is new after a reload. */
const name = ({ tab, layers }: Place) =>
  JSON.stringify([tab, layers.map(({ screens }, index) => screens.slice(index ? 0 : 1).map(({ key }) => key))]);
