import type { Shared } from "../core/app.ts";
import { h } from "./dom.ts";

/** Opens the system's share sheet. False if this browser has none, or refuses it. */
export async function share({ text, url, subject }: Shared): Promise<boolean> {
  if (!navigator.share) return false;
  try {
    // As an address, it gets a preview, and apps that only take links.
    const isAddress = !url && /^https?:\/\/\S+$/.test(text ?? "");
    await navigator.share({
      ...(subject !== undefined && { title: subject }),
      ...(text !== undefined && !isAddress && { text }),
      ...((url || isAddress) && { url: url ?? text }),
    });
    return true;
  } catch (error) {
    // The user changed their mind.
    return error instanceof DOMException && error.name === "AbortError";
  }
}

/** False if the browser refuses. */
export async function copy(text: string): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    // Without https there is only the old way, which copies what is selected.
  }
  const focused = document.activeElement as HTMLElement | null;
  const field = h("textarea", { readonly: true, "aria-hidden": "true" });
  field.value = text;
  field.style.cssText = "position: fixed; opacity: 0";
  // Nothing outside an open dialog can be selected.
  (focused?.closest("dialog") ?? document.body).append(field);
  field.focus();
  field.select();
  const isCopied = document.execCommand?.("copy") ?? false;
  field.remove();
  focused?.focus();
  return isCopied;
}
