import type { Location } from "../core/location.ts";

/** Asks the browser where the user is, which asks the user whether it may. */
export function locate(isPrecise: boolean): Promise<Location> {
  // Without https a browser never asks, and says that the user refused.
  if (!navigator.geolocation || globalThis.isSecureContext === false) return Promise.resolve("unavailable");
  return new Promise((resolve) => {
    navigator.geolocation.getCurrentPosition(
      ({ coords: { latitude, longitude, accuracy } }) => resolve({ latitude, longitude, accuracy }),
      (error) => resolve(error.code === 1 ? "denied" : "unavailable"),
      { enableHighAccuracy: isPrecise, timeout: 20_000, maximumAge: isPrecise ? 0 : 300_000 },
    );
  });
}
