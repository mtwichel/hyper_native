/** A size as people write it. Rounded down, so that nothing larger is promised. */
export function sizeText(bytes: number) {
  const [unit, name] = bytes >= 1e6 ? [1e6, "MB"] : bytes >= 1000 ? [1000, "KB"] : [1, "bytes"];
  return `${Math.floor((bytes / unit) * 10) / 10} ${name}`;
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
