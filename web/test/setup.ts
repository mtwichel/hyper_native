import { JSDOM } from "jsdom";

/** A page, for code that expects a browser. Import this before anything else. */
export const page = new JSDOM('<!doctype html><div id="app"></div>', { url: "http://shop.test/" });
const { window } = page;
for (const name of ["window", "document", "DOMParser", "Node", "Element", "HTMLElement", "HTMLInputElement", "HTMLTextAreaElement", "HTMLSelectElement", "HTMLDialogElement", "Event", "MouseEvent", "KeyboardEvent", "PopStateEvent", "history", "location", "sessionStorage", "localStorage", "getComputedStyle"]) {
  Object.defineProperty(globalThis, name, { value: (window as any)[name], configurable: true, writable: true });
}
globalThis.requestAnimationFrame ??= (run) => setTimeout(() => run(performance.now()), 0) as unknown as number;
console.warn = () => {};

// What jsdom does not have.
const { prototype } = window.HTMLDialogElement;
prototype.showModal = function () {
  this.open = true;
};
prototype.close = function () {
  this.open = false;
};
for (const name of ["addEventListener", "removeEventListener", "dispatchEvent"] as const) {
  Object.defineProperty(globalThis, name, { value: window[name].bind(window), configurable: true });
}
for (const name of ["innerWidth", "innerHeight"] as const) Object.defineProperty(globalThis, name, { value: window[name] });
