import type { Signal } from "../core/signal.ts";

/** In milliseconds, on and off. */
const patterns = { success: [20], warning: [30, 80, 30], error: [50, 60, 50, 60, 50] };

/** Gives a `Signal` to the user, in a browser that can. */
export class Signals {
  private context?: AudioContext;
  private loaded = new Map<string, Promise<AudioBuffer>>();

  constructor(private sounds: ReadonlyMap<string, string>) {
    if (!sounds.size || typeof AudioContext === "undefined") return;
    for (const type of ["click", "keydown"]) addEventListener(type, this.wake, true);
  }

  /** A browser lets a page make sounds only once the user has done something. */
  private wake = () => {
    if (!this.context) {
      // On top of any music, and silent when an iPhone is.
      const session = (navigator as { audioSession?: { type: string } }).audioSession;
      if (session) session.type = "ambient";
      this.context = new AudioContext();
    }
    if (this.context.state !== "running") void this.context.resume().catch(() => {});
  };

  give({ haptic, sound }: Signal) {
    if (haptic) navigator.vibrate?.(patterns[haptic]);
    if (sound) void this.play(sound).catch((error) => console.warn("HyperNative:", error));
  }

  private async play(name: string) {
    const { context } = this;
    const url = this.sounds.get(name);
    // One that this version of the app lacks.
    if (!context || url === undefined) return;
    const load = async () => context.decodeAudioData(await (await fetch(url)).arrayBuffer());
    const loading = this.loaded.get(name) ?? load();
    this.loaded.set(name, loading);
    try {
      const source = new AudioBufferSourceNode(context, { buffer: await loading });
      source.connect(context.destination);
      // Otherwise it would come when it no longer means anything.
      if (context.state === "running") source.start();
    } catch (error) {
      this.loaded.delete(name);
      throw error;
    }
  }

  stop() {
    for (const type of ["click", "keydown"]) removeEventListener(type, this.wake, true);
    void this.context?.close();
  }
}
