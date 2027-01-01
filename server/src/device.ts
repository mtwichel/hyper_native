import type { IncomingHttpHeaders } from "node:http";

/** What an app says about itself and the phone or browser it runs on. Nothing here has been checked. */
export interface Device {
  /** The system: `ios`, `macos`, `android` or `web`. */
  platform?: string;
  /** The app's version, such as `2.1.0`. */
  version?: string;
  /** The app's build number, such as `45`. It is text, since some apps use more than digits. */
  build?: string;
  /** Such as `Europe/Paris`. `Intl` takes it as it is. */
  timeZone?: string;
  /** The user's languages, best first, such as `["fr-CA", "en"]`. `Intl` takes these too. */
  languages?: string[];
  /** Whether the app can show notifications, if the user lets it. */
  canPush: boolean;
  /** Whether the app can remind the user by itself, with `remind`. */
  canRemind: boolean;
  /** What the app has registered for notifications. It comes with every request that is not a `get`. */
  pushToken?: string;
}

/** Whatever is missing or makes no sense is undefined. */
export function parseDevice(headers: IncomingHttpHeaders): Device {
  const client = text(headers["hyper-client"]);
  // Not in quotes, where the app's version is.
  const has = (word: string) => new RegExp(`; *${word} *(;|$)`).test(client.replace(/"[^"]*"/g, ""));
  const parameter = (name: string) => new RegExp(`; *${name}="([^"]+)"`).exec(client)?.[1];
  return {
    // Apps from before `Hyper-Client` send only the other one.
    platform: /^[a-z]+(?= *(;|$))/.exec(client || text(headers["hyper-platform"]))?.[0],
    version: parameter("version"),
    build: parameter("build"),
    timeZone: timeZone(text(headers["hyper-time-zone"])),
    languages: languages(text(headers["accept-language"])),
    canPush: has("push"),
    canRemind: has("reminders"),
    pushToken: text(headers["hyper-push-token"]) || undefined,
  };
}

const text = (header: string | string[] | undefined) => header?.toString().trim() ?? "";

function timeZone(name: string) {
  try {
    if (name) return new Intl.DateTimeFormat("en", { timeZone: name }) && name;
  } catch {
    // Not one that this server knows.
  }
}

function languages(header: string) {
  const found = header.split(",").flatMap((part) => {
    const [tag, ...parameters] = part.split(";").map((each) => each.trim());
    const quality = Number(parameters.find((each) => each.startsWith("q="))?.slice(2) ?? 1);
    try {
      return quality > 0 ? Intl.getCanonicalLocales(tag).map((language) => ({ language, quality })) : [];
    } catch {
      // Such as `*`.
      return [];
    }
  });
  if (found.length) return found.sort((a, b) => b.quality - a.quality).map(({ language }) => language);
}
