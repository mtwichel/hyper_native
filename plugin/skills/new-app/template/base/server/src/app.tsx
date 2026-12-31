import { HyperServer, notFound, reply } from "hyper-native";
import type { Store } from "./store.ts";
import * as views from "./views.tsx";

export function createApp(store: Store) {
  const app = new HyperServer({
    // For an unknown address, and for `notFound()` below. A tap keeps its screen, and only says so.
    notFound: ({ headers }) =>
      headers["hyper-request"] === "fragment" ? reply(undefined, { message: "That's gone." }) : <views.NotFound />,
  });

  app.get("/", () => <views.Shell />);

  // The "items" group marks every screen that lists items. Changing one makes them reload.
  app.get("/items", () => reply(<views.ItemsScreen items={store.all()} />, { groups: ["items"] }));
  app.get("/items/new", () => <views.NewItemScreen />);
  app.get("/items/:id", ({ params }) => {
    const item = store.find(params.id);
    return item ? <views.ItemScreen item={item} /> : notFound();
  });
  app.post("/items", ({ form }) => {
    const values = { title: form.get("title")?.trim() ?? "", notes: form.get("notes")?.trim() ?? "" };
    if (!values.title) return reply(<views.NewItemScreen {...values} error="Give it a title." />, { status: 422 });
    store.add(values.title, values.notes);
    return reply(undefined, { invalidates: ["items"], close: "sheet" });
  });
  // From a swipe on the list, where nothing closes, and from the item's own screen.
  app.delete("/items/:id", ({ params, query }) => {
    store.remove(params.id);
    return reply(undefined, { invalidates: ["items"], close: query.has("close") ? "screen" : undefined });
  });

  app.get("/about", () => <views.AboutScreen />);
  return app;
}
