import type { Message } from "../core/message.ts";

/** Opens an address outside the app. Returns what to tell the user if that may not have worked. */
export async function openExternally(url: URL): Promise<Message | undefined> {
  if (url.protocol === "http:" || url.protocol === "https:") {
    // With "noopener" the browser would not say whether it blocked this, as it may some time after a tap.
    const page = window.open("about:blank", "_blank");
    if (!page) return { text: "The browser blocked a new tab.", link: { label: "Open", url } };
    page.opener = null;
    page.location.href = url.href;
    return;
  }
  // A page can't ask whether an app took it, but can see that the user went there.
  let hasLeft = false;
  const leave = () => (hasLeft = true);
  const signs = ["blur", "pagehide", "visibilitychange"];
  for (const sign of signs) addEventListener(sign, leave, true);
  location.href = url.href;
  await new Promise((resolve) => setTimeout(resolve, 1500));
  for (const sign of signs) removeEventListener(sign, leave, true);
  return hasLeft || document.hidden ? undefined : { text: "If nothing opened, no app on this device can open this." };
}
