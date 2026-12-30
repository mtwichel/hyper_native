import type { HyperApp } from "../core/app.ts";

/**
 * What the page around the app can ask of it. Make one, and give it to `mount`.
 *
 * It works from the start: a link that arrives before the app does is opened as soon as it can be.
 */
export class HyperController {
  private app?: HyperApp;
  private link?: string;

  /**
   * Opens the screen at a link or path, such as that of a notification. Someone who has to sign in
   * first gets it after that. Links to other servers are ignored. The page's own address needs no call.
   */
  open(link: string) {
    if (this.app) void this.app.openLink(link);
    else this.link = link;
  }

  /** Call it when the push service has a new token. The app then asks the `push` function for it. */
  pushTokenChanged() {
    this.app?.refreshPush();
  }

  /** @internal */
  attach(app: HyperApp | undefined) {
    this.app = app;
    if (!app || this.link === undefined) return;
    void app.openLink(this.link);
    this.link = undefined;
  }
}
