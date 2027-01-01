import type { IncomingHttpHeaders } from "node:http";

/** What came with a control that has `ask="location"`. Nothing here has been checked but that it is on the Earth. */
export type SentLocation =
  | {
      permission: "granted";
      latitude: number;
      longitude: number;
      /** How far from there the user may be, in meters. */
      accuracy: number;
    }
  | {
      /** The user refused, or the device can't tell. */
      permission: "denied" | "unavailable";
    };

/** Undefined if the control didn't ask, or the app is from before it could. */
export function parseLocation(headers: IncomingHttpHeaders): SentLocation | undefined {
  const text = headers["hyper-location"]?.toString().trim() ?? "";
  if (text === "denied" || text === "unavailable") return { permission: text };
  const number = "(-?\\d{1,12}(?:\\.\\d+)?)";
  const parts = new RegExp(`^granted; latitude=${number}; longitude=${number}; accuracy=${number}$`).exec(text);
  if (!parts) return;
  const [latitude, longitude, accuracy] = parts.slice(1).map(Number) as [number, number, number];
  if (Math.abs(latitude) > 90 || Math.abs(longitude) > 180 || accuracy < 0) return { permission: "unavailable" };
  return { permission: "granted", latitude, longitude, accuracy };
}
