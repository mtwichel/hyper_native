const haptics = ["success", "warning", "error"] as const;

/** What the user feels or hears when an answer arrives. */
export interface Signal {
  haptic?: (typeof haptics)[number];
  /** The name of a sound that the app has registered. */
  sound?: string;
}

/** Undefined if the answer asks for neither. */
export function parseSignal(headers: Headers): Signal | undefined {
  const haptic = haptics.find((haptic) => haptic === headers.get("hyper-haptic"));
  const sound = headers.get("hyper-sound") ?? undefined;
  return haptic || sound ? { haptic, sound } : undefined;
}
