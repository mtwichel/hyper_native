const tones = ["accent", "secondary", "success", "warning", "danger"] as const;

/** Something to tell the user briefly, over whatever is on screen. */
export interface Message {
  text: string;
  tone?: (typeof tones)[number];
  /** For what the browser lets only the user do. */
  link?: { label: string; url: URL };
}

/** Reads `Nav-Message`: maybe a tone, and then percent-encoded text. */
export function parseMessage(header: string | null): Message | undefined {
  const [, word, rest] = /^(\S+) +(.+)$/.exec(header?.trim() ?? "") ?? [];
  const tone = tones.find((tone) => tone === word);
  let text = tone ? rest! : (header?.trim() ?? "");
  try {
    text = decodeURIComponent(text);
  } catch {
    // Not encoded, and still better than nothing.
  }
  return text ? { text, tone } : undefined;
}
