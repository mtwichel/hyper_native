/** A page for signing in that is open now, outside the app. */
export interface SignIn {
  /** The path to ask the app's own server for afterwards. */
  callback: string;
  /** From the address of the page. Whoever comes back has to know it. */
  state: string;
}

/** How it ended: with the address that the browser was sent back to, or without one. */
export type SignInResult = { returned: string } | "cancelled" | "failed";

/** What to ask the server for. Undefined if it was not this sign-in that ended. */
export function answerAddress({ callback, state }: SignIn, result: SignInResult): string | undefined {
  const join = callback.includes("?") ? "&" : "?";
  if (typeof result === "string") return `${callback}${join}cancelled=true`;
  const query = /\?([^#]*)/.exec(result.returned)?.[1] ?? "";
  const states = new URLSearchParams(query).getAll("state");
  return states.length === 1 && states[0] === state ? `${callback}${join}${query}` : undefined;
}
