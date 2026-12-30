import type { SignInResult } from "../core/sign-in.ts";

/** Takes the whole page to another one for signing in. The result comes when this page is back. */
export class SignInRedirect {
  /** How it ended, if this page was opened by the way back. */
  private result?: SignInResult;

  /** `saved` is what the app saved when it left, and `isReturning` whether the user went back by themselves. */
  constructor(saved: string | null, isReturning: boolean) {
    let callback: unknown;
    try {
      callback = JSON.parse(saved ?? "null")?.signIn?.callback;
    } catch {}
    if (typeof callback !== "string") return;
    if (isReturning) this.result = "cancelled";
    else if (new URL(callback, location.href).pathname === location.pathname) {
      this.result = { returned: location.href };
      // It works only once, and nobody should share or bookmark it.
      history.replaceState(null, "", "/");
    }
  }

  get hasReturned() {
    return typeof this.result === "object";
  }

  /** Without an address, waits for the one that was open before this page loaded. */
  async run(url: URL | undefined, save: () => void): Promise<SignInResult> {
    if (!url) return this.result ?? "cancelled";
    save();
    location.assign(url);
    // Only if the browser kept this page as it was, and the user goes back to it.
    return new Promise((resolve) => {
      const onShow = (event: PageTransitionEvent) => {
        if (!event.persisted) return;
        removeEventListener("pageshow", onShow);
        resolve("cancelled");
      };
      addEventListener("pageshow", onShow);
    });
  }
}
