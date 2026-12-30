import type { Context } from "./registry.ts";

const warned = new Set<string>();

/** Tells whoever runs a debug build about markup that can't work, once for each message. */
export function warn(context: Context, message: string) {
  if (!context.isDebug || warned.has(message)) return;
  warned.add(message);
  console.warn(`HyperNative: ${message}`);
}
