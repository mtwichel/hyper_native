/** Something that happened in the client, for the app's own analytics or crash reports. */
export interface HyperEvent {
  /**
   * `screen` when a screen shows, also from a copy or by going back. `control` when the user has used a control.
   * `failure` when a request got an error, nothing at all, or something that the client can't use.
   */
  readonly kind: "screen" | "control" | "failure";
  /** Of the screen or the request, without its query, which can hold what the user has entered. */
  readonly url: URL;
  /** Of the request that a control sends, or that failed. */
  readonly method?: string;
  /** Of the answer that a screen shows, unless that is a copy, or of the one that failed. */
  readonly status?: number;
  /** The control's own `id`. */
  readonly id?: string;
}

/** An address without anything that the user may have entered. */
export function withoutQuery(url: URL): URL {
  const bare = new URL(url);
  bare.search = "";
  bare.hash = "";
  return bare;
}
