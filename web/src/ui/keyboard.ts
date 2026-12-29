/**
 * Fits the app above the on-screen keyboard. Browsers lay the keyboard over the page, and
 * push the top of it out of view, which is where a sheet has its buttons. Returns a function that ends it.
 */
export function avoidKeyboard(root: HTMLElement): () => void {
  const viewport = window.visualViewport;
  if (!viewport) return () => {};
  let isOpen = false;
  const update = () => {
    // Someone who zooms in also sees less, but wants everything to stay where it is.
    const isZoomed = Math.abs(viewport.scale - 1) > 0.01;
    const wasOpen = isOpen;
    // Not innerHeight, which shrinks along in Safari.
    isOpen = !isZoomed && document.documentElement.clientHeight - viewport.height > 150;
    root.classList.toggle("h-keyboard", isOpen);
    if (!isOpen) return;
    root.style.setProperty("--h-view-top", `${viewport.offsetTop}px`);
    root.style.setProperty("--h-view-height", `${viewport.height}px`);
    if (!wasOpen) document.activeElement?.scrollIntoView({ block: "nearest" });
  };
  viewport.addEventListener("resize", update);
  viewport.addEventListener("scroll", update);
  return () => {
    viewport.removeEventListener("resize", update);
    viewport.removeEventListener("scroll", update);
  };
}
