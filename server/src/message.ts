import { Buffer } from "node:buffer";
import type { Tone } from "./jsx-runtime.ts";

/** Something to tell the user briefly, over whatever is on screen. */
export type Message = string | { text: string; tone?: Tone };

/** A header can't carry most characters as they are, so the text is percent-encoded UTF-8. */
export function messageHeader(message: Message) {
  const { text, tone } = typeof message === "string" ? { text: message } : message;
  // Through bytes, since half of a surrogate pair can't be encoded.
  const encoded = encodeURIComponent(Buffer.from(text).toString());
  return tone ? `${tone} ${encoded}` : encoded;
}
