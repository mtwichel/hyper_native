import { fit, renamed } from "../core/files.ts";
import { h } from "./dom.ts";

/** The same picture, with no side longer than `pixels`. Undefined if it is no larger, or can't be read here. */
export async function shrink(file: File, pixels: number): Promise<File | undefined> {
  // It has no pixels of its own.
  if (file.type === "image/svg+xml") return;
  const url = URL.createObjectURL(file);
  try {
    const image = h("img", { src: url });
    await image.decode();
    // The browser has turned it the right way up already.
    const size = fit(image.naturalWidth, image.naturalHeight, pixels);
    if (!size) return;
    const canvas = h("canvas", size);
    const context = canvas.getContext("2d")!;
    context.imageSmoothingQuality = "high";
    context.drawImage(image, 0, 0, size.width, size.height);
    const type = file.type === "image/png" || hasClearPixels(context, size) ? "image/png" : "image/jpeg";
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, 0.85));
    return blob ? new File([blob], renamed(file.name, file.type, type), { type }) : undefined;
  } catch {
    return;
  } finally {
    URL.revokeObjectURL(url);
  }
}

function hasClearPixels(context: CanvasRenderingContext2D, { width, height }: { width: number; height: number }) {
  const { data } = context.getImageData(0, 0, width, height);
  for (let alpha = 3; alpha < data.length; alpha += 4) if (data[alpha]! < 255) return true;
  return false;
}
