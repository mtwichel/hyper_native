/** What the client itself says. Everything else comes from the server. */
export interface Words {
  // Messages
  unreachable: string;
  somethingWrong: string;
  uploadFailed: string;
  tooLarge: string;
  /** `size` is such as `2.5 MB`. */
  fileTooLarge: (size: string) => string;
  /** A size below 1 KB. */
  bytes: (count: number) => string;
  /** `time` is as the browser writes it, with the date if that isn't today. */
  showingOld: (time: string) => string;
  loadFailed: string;
  signInNotOpened: string;
  signInFailed: string;
  maybeNoApp: string;
  tabBlocked: string;
  copied: string;
  notCopied: string;
  // Buttons
  retry: string;
  ok: string;
  cancel: string;
  done: string;
  back: string;
  close: string;
  discard: string;
  more: string;
  open: string;
  choose: string;
  chooseFile: string;
  removeFile: string;
  search: string;
  add: string;
  addValue: (text: string) => string;
  remove: (label: string) => string;
  // Read aloud
  selected: string;
  loading: string;
  progress: string;
  sending: string;
  image: string;
  decrease: (label: string) => string;
  increase: (label: string) => string;
  timeLeft: string;
  /** With hours, `seconds` is 0. */
  duration: (hours: number, minutes: number, seconds: number) => string;
  suggestions: (count: number) => string;
  qrCode: string;
  barcode: string;
  map: string;
  pin: string;
}

const counted = (count: number, unit: string) => `${count} ${unit}${count === 1 ? "" : "s"}`;
const spoken = (...parts: [number, string][]) => parts.filter(([count]) => count).map((part) => counted(...part)).join(" ") || "0 seconds";

/** What it says unless the app has words of its own. */
export const english: Words = {
  unreachable: "Can't reach the server. Check your connection and try again.",
  somethingWrong: "Something went wrong. Please try again.",
  uploadFailed: "The file could not be uploaded. Please try again.",
  tooLarge: "That is too large to send.",
  fileTooLarge: (size) => `That file is too large. Choose one of at most ${size}.`,
  bytes: (count) => `${count} bytes`,
  showingOld: (time) => `Can't reach the server. Showing what was here at ${time}.`,
  loadFailed: "Couldn't load this",
  signInNotOpened: "Couldn't open the page to sign in.",
  signInFailed: "Signing in didn't work. Please try again.",
  maybeNoApp: "If nothing opened, no app on this device can open this.",
  tabBlocked: "The browser blocked a new tab.",
  copied: "Copied",
  notCopied: "Couldn't copy this.",
  retry: "Try again",
  ok: "OK",
  cancel: "Cancel",
  done: "Done",
  back: "Back",
  close: "Close",
  discard: "Discard",
  more: "More",
  open: "Open",
  choose: "Choose",
  chooseFile: "Choose a file",
  removeFile: "Remove file",
  search: "Search",
  add: "Add",
  addValue: (text) => `Add “${text}”`,
  remove: (label) => `Remove ${label}`,
  selected: "Selected",
  loading: "Loading",
  progress: "Progress",
  sending: "Sending",
  image: "Image",
  decrease: (label) => `Decrease ${label}`,
  increase: (label) => `Increase ${label}`,
  timeLeft: "Time left",
  duration: (hours, minutes, seconds) => spoken([hours, "hour"], [minutes, "minute"], [seconds, "second"]),
  suggestions: (count) => counted(count, "suggestion"),
  qrCode: "QR code",
  barcode: "Barcode",
  map: "Map",
  pin: "Pin",
};

/** The app's own words, or a function that returns them if they can change. */
export type OwnWords = Partial<Words> | (() => Partial<Words>);

/** The app's own words now, with English for what it left out. */
export function wordsOf(own: OwnWords = {}): Words {
  const given = typeof own === "function" ? own() : own;
  return { ...english, ...Object.fromEntries(Object.entries(given).filter(([, word]) => word !== undefined)) };
}

/** Changes when any of the words does, also if the app makes its functions anew each time. */
export const wordsKey = (words: Words) => JSON.stringify([
  words, words.fileTooLarge(""), words.bytes(2), words.showingOld(""), words.addValue(""), words.remove(""), words.decrease(""), words.increase(""),
  words.duration(1, 2, 3), words.suggestions(2),
]);
