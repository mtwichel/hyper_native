import { HyperServer, reply } from "hyper-native";
import * as views from "./views.tsx";
import { milks, sizes, type Milk, type Size, type Store } from "./store.ts";

const notFound = () => reply(<views.NotFound />, { status: 404 });

export function coffeeApp(store: Store) {
  const app = new HyperServer();

  app.get("/", () => <views.Shell store={store} />);

  // Menu
  app.get("/menu", () => reply(<views.MenuScreen store={store} />, { groups: ["menu"] }));
  app.get("/menu/results", ({ query }) => <views.MenuList store={store} query={query.get("q") ?? ""} />);
  app.get("/menu/:id", ({ params }) => {
    const drink = store.drink(params.id);
    return drink ? <views.DrinkScreen store={store} drink={drink} /> : notFound();
  });
  app.post("/menu/:id/favorite", ({ params }) => {
    const drink = store.drink(params.id);
    if (!drink) return notFound();
    if (!store.favorites.delete(drink.id)) store.favorites.add(drink.id);
    // The menu below also shows favorites, so it's now out of date.
    return reply(<views.FavoriteButton store={store} drink={drink} />, { invalidates: ["menu"] });
  });
  app.get("/menu/:id/customise", ({ params }) => {
    const drink = store.drink(params.id);
    return drink ? <views.CustomiseScreen drink={drink} /> : notFound();
  });
  app.get("/milk", () => <views.MilkScreen />);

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
    return reply(<response><views.BagUpdate store={store} /></response>, { close: "sheet", invalidates: ["bag"] });
  });
  app.delete("/bag/:id", ({ params }) => {
    store.remove(Number(params.id));
    return (
      <response>
        <views.BagContents store={store} />
        <views.BagUpdate store={store} />
      </response>
    );
  });

  // Orders
  app.get("/orders", () => reply(<views.OrdersScreen store={store} />, { groups: ["orders"] }));
  app.post("/orders", () => {
    const order = store.place();
    if (!order) return reply(<views.BagScreen store={store} />, { status: 409 });
    return reply(<views.Counts store={store} />, {
      close: "sheet",
      tab: "orders",
      open: `push /orders/${order.id}`,
      invalidates: ["orders", "bag"],
    });
  });
  app.get("/orders/:id", ({ params }) => {
    const order = store.order(Number(params.id));
    return order ? <views.OrderScreen store={store} order={order} /> : notFound();
  });
  app.get("/orders/:id/progress", ({ params }) => {
    const order = store.order(Number(params.id));
    if (!order) return notFound();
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
  app.get("/account/about", () => <views.AboutScreen />);

  return app;
}
