/**
 * In landscape, Chrome on Android keeps the page clear of the camera, and still says how much
 * room the camera takes. Then there is nothing left to avoid. Returns a function that ends it.
 */
export function avoidEdgesOnce(root: HTMLElement): () => void {
  // On an iPhone, the screen's width stays what it is upright.
  const update = () => {
    const { width, height } = window.screen;
    root.classList.toggle("h-clear", Math.max(width, height) - document.documentElement.clientWidth > 20);
  };
  update();
  window.addEventListener("resize", update);
  return () => window.removeEventListener("resize", update);
}
