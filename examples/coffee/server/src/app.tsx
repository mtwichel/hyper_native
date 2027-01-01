import { HyperServer, notFound, reply } from "hyper-native";
import * as views from "./views.tsx";
import { milks, sizes, type Milk, type Size, type Store } from "./store.ts";

const hour = 3600, day = 24 * hour, week = 7 * day;
/** Shows the last copy at once, and a new one a moment later. */
const usual = { staleWhileRevalidate: day, staleIfError: week };
/** The same every time, so there is no need to ask. */
const fixed = { maxAge: hour, ...usual };
/** An old state would mislead, unless the notice says how old it is. */
const offlineOnly = { staleIfError: week };

export function coffeeApp(store: Store) {
  const app = new HyperServer({
    // A tap keeps its screen, and only says so.
    notFound: ({ headers }) =>
      headers["hyper-request"] === "fragment" ? reply(undefined, { message: "That's gone." }) : <views.NotFound />,
  });

  // In no group: a copy that the next launch replaces anyway is better than none.
  app.get("/", () => reply(<views.Shell store={store} />, { cache: usual }));
  app.get("/theme", () => reply(<views.Theme />, { cache: usual }));

  // Menu. "bag-count" is for every screen with the bag button, since its badge is in the copy too.
  app.get("/menu", () => reply(<views.MenuScreen store={store} />, { groups: ["menu", "bag-count"], cache: usual }));
  app.get("/menu/results", ({ query }) => <views.MenuList store={store} query={query.get("q") ?? ""} />);
  app.get("/menu/:id", ({ params }) => {
    const drink = store.drink(params.id);
    if (!drink) return notFound();
    return reply(<views.DrinkScreen store={store} drink={drink} />, { groups: [`drink-${drink.id}`, "bag-count"], cache: usual });
  });
  app.post("/menu/:id/favorite", ({ params }) => {
    const drink = store.drink(params.id);
    if (!drink) return notFound();
    if (!store.favorites.delete(drink.id)) store.favorites.add(drink.id);
    // The menu below also shows favorites, so it's now out of date. So is any copy of this screen.
    return reply(<views.FavoriteButton store={store} drink={drink} />, { invalidates: ["menu", `drink-${drink.id}`] });
  });
  app.get("/menu/:id/customise", ({ params }) => {
    const drink = store.drink(params.id);
    return drink ? <views.CustomiseScreen drink={drink} /> : notFound();
  });
  app.get("/milk", () => reply(<views.MilkScreen />, { cache: fixed }));

  // Bag
  app.get("/bag", () => reply(<views.BagScreen store={store} />, { groups: ["bag"] }));
  app.post("/bag", ({ form, query }) => {
    const drink = store.drink(query.get("drink") ?? "");
    if (!drink) return notFound();
    const values = {
      size: (form.get("size") ?? "m") as Size,
      milk: (form.get("milk") ?? "whole") as Milk,
      shots: Number(form.get("shots") ?? 0),
      name: (form.get("name") ?? "").trim(),
    };
    if (!(values.size in sizes) || !(values.milk in milks) || !(values.shots >= 0 && values.shots <= 4)) {
      return reply(undefined, { status: 400 });
    }
    if (!values.name) {
      return reply(<views.CustomiseScreen drink={drink} values={values} error="We need a name to call out." />, { status: 422 });
    }
    store.add({ drink, ...values });
    return reply(<response><views.BagUpdate store={store} /></response>, { close: "sheet", invalidates: ["bag", "bag-count"] });
  });
  app.delete("/bag/:id", ({ params }) => {
    store.remove(Number(params.id));
    return reply(
      <response>
        <views.BagContents store={store} />
        <views.BagUpdate store={store} />
      </response>,
      { invalidates: ["bag-count"] },
    );
  });

  // Orders
  app.get("/orders", () => reply(<views.OrdersScreen store={store} />, { groups: ["orders"], cache: offlineOnly }));
  app.post("/orders", () => {
    const order = store.place();
    if (!order) return reply(<views.BagScreen store={store} />, { status: 409 });
    return reply(<views.Counts store={store} />, {
      close: "sheet",
      tab: "orders",
      open: `push /orders/${order.id}`,
      invalidates: ["orders", "bag", "bag-count"],
    });
  });
  app.get("/orders/:id", ({ params }) => {
    const order = store.order(Number(params.id));
    return order ? reply(<views.OrderScreen store={store} order={order} />, { groups: ["orders"], cache: offlineOnly }) : notFound();
  });
  app.get("/orders/:id/progress", ({ params }) => {
    const order = store.order(Number(params.id));
    // This one asks by itself, so a message would come back every time.
    if (!order) return reply(<views.NotFound />, { status: 404 });
    return (
      <response>
        <views.Progress store={store} order={order} />
        <views.BagUpdate store={store} />
        <views.OrdersUpdate store={store} />
      </response>
    );
  });
  app.delete("/orders/:id", ({ params }) => {
    store.cancel(Number(params.id));
    return reply(<views.Counts store={store} />, { close: "screen", invalidates: ["orders"] });
  });

  // Account
  app.get("/account", () => <views.AccountScreen store={store} />);
  app.post("/account/settings", ({ form }) => {
    if (form.has("offers")) store.settings.offers = form.get("offers") === "true";
    if (form.has("receipts")) store.settings.receipts = form.get("receipts") === "true";
    return reply(undefined);
  });
  app.get("/account/card", () => <views.CardScreen />);
  app.get("/account/about", () => reply(<views.AboutScreen />, { cache: fixed }));

  return app;
}
