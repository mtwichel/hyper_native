import { HyperApp } from "../core/app.ts";
import { SentRequests } from "../core/sent-requests.ts";
import { wordsKey, type OwnWords } from "../core/words.ts";
import { h } from "./dom.ts";
import type { Context, Registry } from "./registry.ts";
import { ScreenView } from "./screen.ts";
import { Children } from "./view.ts";

export interface PreviewOptions {
  registry: Registry;
  /** Gets what would have been sent. */
  sent?: SentRequests;
  /** As for `mount`. */
  words?: OwnWords;
}

/**
 * Draws a piece of markup in `host` with your components, without a server. For tests, and tools such as Storybook.
 * Returns a function that ends it. Its look is the page's own style sheet, as for `mount`.
 *
 * The markup is one or more elements, or a whole `<screen>`. Its controls work, but nothing is sent, no screen opens,
 * and a `confirm` counts as agreed to. Throws an error if the markup can't be read.
 */
export function preview(host: HTMLElement, markup: string, { registry, sent = new SentRequests(), words }: PreviewOptions): () => void {
  let isStopped = false;
  let isScheduled = false;
  let update = () => {};
  const app = new HyperApp({
    home: new URL("https://preview.invalid/"), transport: sent.transport, inputs: registry.inputs, catalogs: registry.catalogs,
    words, isDebug: true, isPreview: true,
    onChange: () => {
      if (isScheduled) return;
      isScheduled = true;
      queueMicrotask(() => {
        isScheduled = false;
        if (isStopped) return;
        context.wordsKey = wordsKey(app.words);
        update();
        for (const watch of context.watchers) watch();
      });
    },
  });
  app.preview(markup);
  const layer = app.single!;
  const context: Context = { app, registry, isDebug: true, wordsKey: wordsKey(app.words), watchers: new Set() };
  let view: { element: HTMLElement; remove(): void };
  if (/^\s*<screen/.test(markup)) {
    const screen = new ScreenView(context, layer.root, layer);
    update = () => screen.update();
    view = screen;
  } else {
    const element = h("div");
    const children = new Children(context, layer.root);
    update = () => children.pass(() => children.fill(element, layer.root.content?.children ?? []));
    update();
    view = { element, remove: () => (children.remove(), element.remove()) };
  }
  const root = h("div", { class: "h-app h-preview" }, view.element);
  host.append(root);
  return () => {
    isStopped = true;
    app.stop();
    view.remove();
    root.remove();
  };
}
