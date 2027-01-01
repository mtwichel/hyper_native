import type { Words } from "./words.ts";

/** A size as people write it. Rounded down, so that nothing larger is promised. */
export function sizeText(bytes: number, words: Words) {
  const inUnit = (unit: number) => Math.floor((bytes / unit) * 10) / 10;
  return bytes >= 1e6 ? `${inUnit(1e6)} MB` : bytes >= 1000 ? `${inUnit(1000)} KB` : words.bytes(inUnit(1));
}

/** Whether `max-pixels` is for it. A GIF would lose its animation. */
export const canShrink = (file: File) => file.type.startsWith("image/") && file.type !== "image/gif";

/** The size with no side longer than `pixels`, or undefined if it has none that is. */
export function fit(width: number, height: number, pixels: number): { width: number; height: number } | undefined {
  const scale = pixels / Math.max(width, height);
  if (!(scale < 1)) return;
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

/** A picture's name with the ending of its new type, which is a PNG or a JPEG. */
export const renamed = (name: string, old: string, type: string) =>
  old === type ? name : name.replace(/(?<=.)\.[^.]*$/, "") + (type === "image/png" ? ".png" : ".jpg");
