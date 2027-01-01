import type { HyperElement } from "./element.ts";

/** What the browser says when a control asks where the user is. `accuracy` is how far off it may be, in meters. */
export type Location = { latitude: number; longitude: number; accuracy: number } | "denied" | "unavailable";

/** For `Hyper-Location`. If not precise, to two decimals, which is about a kilometer. */
export function locationHeader(location: Location, isPrecise: boolean) {
  if (typeof location === "string") return location;
  const degrees = (value: number) => value.toFixed(isPrecise ? 6 : 2);
  // What rounding adds.
  const meters = Math.max(0, location.accuracy) + (isPrecise ? 0 : 800);
  return `granted; latitude=${degrees(location.latitude)}; longitude=${degrees(location.longitude)}; accuracy=${meters.toFixed(0)}`;
}

/** Whether a control asks for the location, and which one. */
export function locationAsked(element: HyperElement) {
  const ask = element.get("ask");
  return ask === "location" ? "approximate" : ask === "precise-location" ? "precise" : undefined;
}

/** Whether only the user runs it, and never the app by itself. */
export const isRunByHand = ({ trigger }: HyperElement) => trigger === undefined || trigger === "tap" || trigger === "change";
