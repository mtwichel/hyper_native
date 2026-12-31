import type { HyperElement } from "./element.ts";

/** When something on a screen is due, in milliseconds. */
export interface Timer {
  after: number;
  at: number;
  isDone: boolean;
}

/** How long after it arrived a control with `trigger="after 20s"` is due, in milliseconds. */
export function delayOf(element: HyperElement): number | undefined {
  const seconds = Number(/^after (\d+(?:\.\d+)?)s$/.exec(element.get("trigger") ?? "")?.[1]);
  return seconds >= 0.5 ? Math.round(seconds * 1000) : undefined;
}

/**
 * Starts the time of what has just arrived, and forgets what has gone. The rest goes on, unless the
 * server gave it another time. `isKnown` says whether a tag is drawn, so that its `<fallback>` isn't.
 */
export function track(timers: Map<number, Timer>, content: HyperElement | undefined, now: number, isKnown: (tag: string) => boolean) {
  const live = new Set<number>();
  const visit = (element: HyperElement) => {
    const after = delayOf(element);
    if (after !== undefined) {
      live.add(element.uid);
      if (timers.get(element.uid)?.after !== after) timers.set(element.uid, { after, at: now + after, isDone: false });
    }
    for (const child of element.children) if (child.tag !== "fallback" || !isKnown(element.tag)) visit(child);
  };
  if (content) visit(content);
  for (const uid of timers.keys()) if (!live.has(uid)) timers.delete(uid);
}

/** How long until the next one is due. Undefined if none is left. */
export function untilDue(timers: Map<number, Timer>, now: number): number | undefined {
  const waiting = [...timers.values()].filter((timer) => !timer.isDone).map((timer) => Math.max(0, timer.at - now));
  return waiting.length ? Math.min(...waiting) : undefined;
}

/** Those that are due now, each only once. */
export function takeDue(timers: Map<number, Timer>, now: number): number[] {
  const due = [...timers].filter(([, timer]) => !timer.isDone && timer.at <= now);
  for (const [, timer] of due) timer.isDone = true;
  return due.sort(([, a], [, b]) => a.at - b.at).map(([uid]) => uid);
}
