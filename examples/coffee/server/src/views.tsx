import {
  describe, drinks, itemPrice, milks, money, steps, total,
  type Drink, type Milk, type Order, type Size, type Store,
} from "./store.ts";

type WithStore = { store: Store };

export const Shell = ({ store }: WithStore) => (
  <app theme="/theme">
    <tab id="menu" title="Menu" icon="cup" href="/menu" />
    <tab id="orders" title="Orders" icon="receipt" href="/orders" badge={store.activeCount || undefined} />
    <tab id="account" title="Account" icon="person" href="/account" />
  </app>
);

/** Change it, and the apps have the new colors the next time they open. */
export const Theme = () => (
  <theme>
    <color name="accent" value="#7b4f2e" dark="#f0bd95" />
  </theme>
);

export const NotFound = () => (
  <screen title="Not found">
    <empty title="That's gone" message="It may have been removed." icon="question">
      <button label="Back to the start" close="root" />
    </empty>
  </screen>
);

// Shared pieces

/** The same id on several screens. An update changes every one that is alive. */
const BagButton = ({ store }: WithStore) => (
  <button id="bag-button" placement="primary" icon="bag" label="Bag" badge={store.bag.length || undefined} get="/bag" open="sheet" />
);

export const BagUpdate = ({ store }: WithStore) => <update target="#bag-button" badge={store.bag.length || ""} />;
export const OrdersUpdate = ({ store }: WithStore) => <update target="#tab-orders" badge={store.activeCount || ""} />;

export const Counts = ({ store }: WithStore) => (
  <response>
    <BagUpdate store={store} />
    <OrdersUpdate store={store} />
  </response>
);

// Menu

export const MenuScreen = ({ store }: WithStore) => (
  <screen title="Menu" title-display="large">
    <toolbar>
      <BagButton store={store} />
    </toolbar>
    <search name="q" placeholder="Find a drink" get="/menu/results" target="#results" />
    <MenuList store={store} query="" />
  </screen>
);

export const MenuList = ({ store, query }: WithStore & { query: string }) => {
  const found = store.search(query);
  const kinds = [...new Set(found.map((drink) => drink.kind))];
  if (found.length === 0) {
    return <empty id="results" title="No drinks found" message={`Nothing matches “${query}”.`} icon="search" />;
  }
  return (
    <list id="results">
      {kinds.map((kind) => (
        <section id={`kind-${kind}`} header={kind}>
          {found.filter((drink) => drink.kind === kind).map((drink) => (
            <drink-card
              id={`drink-${drink.id}`}
              name={drink.name} note={drink.note} price={money(drink.price)} color={drink.color}
              favorite={store.favorites.has(drink.id)}
              get={`/menu/${drink.id}`} open="push" loading-title={drink.name}
            />
          ))}
        </section>
      ))}
    </list>
  );
};

type WithDrink = { drink: Drink };

export const FavoriteButton = ({ store, drink }: WithStore & WithDrink) => {
  const on = store.favorites.has(drink.id);
  return (
    <button
      id="favorite" placement="primary" icon={on ? "heart-filled" : "heart"}
      label={on ? "Remove from favorites" : "Add to favorites"}
      post={`/menu/${drink.id}/favorite`} target="this"
    />
  );
};

export const DrinkScreen = ({ store, drink }: WithStore & WithDrink) => (
  <screen title={drink.name} title-display="inline">
    <toolbar>
      <FavoriteButton store={store} drink={drink} />
      <BagButton store={store} />
      <button placement="secondary" icon="info" label="About our milk" get="/milk" open="sheet" />
      <button placement="bottom" style="primary" label="Customise and add" get={`/menu/${drink.id}/customise`} open="sheet" />
    </toolbar>
    <list>
      <section>
        <drink-hero color={drink.color} price={money(drink.price)} />
        <text>{drink.about}</text>
      </section>
      <section header="If you like this">
        {drink.pairs.map((id) => drinks.find((other) => other.id === id)!).map((other) => (
          <item
            id={`pair-${other.id}`} title={other.name} subtitle={other.note} detail={money(other.price)}
            get={`/menu/${other.id}`} open="push" loading-title={other.name}
          />
        ))}
      </section>
    </list>
  </screen>
);

interface CustomiseProps extends WithDrink {
  values?: { size: Size; milk: Milk; shots: number; name: string };
  error?: string;
}

/** Shown empty in a sheet, and again, filled in, when something is wrong. */
export const CustomiseScreen = ({ drink, values, error }: CustomiseProps) => (
  <screen title={drink.name} title-display="inline">
    <toolbar>
      <button placement="cancel" label="Cancel" close="sheet" />
      <button placement="confirm" label="Add" submit="customise" />
    </toolbar>
    <form id="customise" post={`/bag?drink=${drink.id}`}>
      <list>
        <section header="Size">
          <cup-size name="size" value={values?.size ?? "m"} />
        </section>
        <section>
          <picker name="milk" label="Milk" value={values?.milk ?? "whole"}>
            {Object.entries(milks).map(([value, label]) => <option value={value} label={label} />)}
          </picker>
          <stepper name="shots" label="Extra shots" min={0} max={4} value={values?.shots ?? 0} />
          <item title="About our milk" icon="info" get="/milk" open="push" loading-title="Our milk" />
        </section>
        <section header="Name on the cup">
          <text-field name="name" placeholder="Your name" value={values?.name ?? ""} error={error} />
        </section>
      </list>
    </form>
  </screen>
);

export const MilkScreen = () => (
  <screen title="Our milk" title-display="inline">
    <list>
      <item title="Whole" subtitle="From a dairy 20 miles away" />
      <item title="Oat" subtitle="Made for steaming" />
      <item title="Almond" subtitle="Contains nuts" />
    </list>
  </screen>
);

// Bag

export const BagScreen = ({ store }: WithStore) => (
  <screen title="Your bag" title-display="inline">
    <toolbar>
      <button placement="cancel" label="Close" close="sheet" />
    </toolbar>
    <BagContents store={store} />
  </screen>
);

export const BagContents = ({ store }: WithStore) =>
  store.bag.length === 0 ? (
    <empty id="bag" title="Your bag is empty" message="Drinks you add show up here." icon="bag" />
  ) : (
    <list id="bag">
      <section footer="Swipe a drink to remove it.">
        {store.bag.map((item) => (
          <item id={`bag-${item.id}`} title={item.drink.name} subtitle={`${describe(item)} · for ${item.name}`} detail={money(itemPrice(item))}>
            <swipe-actions>
              <button label="Remove" icon="trash" role="destructive" delete={`/bag/${item.id}`} target="#bag" />
            </swipe-actions>
          </item>
        ))}
      </section>
      <section>
        <item title="Total" detail={money(total(store.bag))} />
        <button style="primary" label="Place order" post="/orders" />
      </section>
    </list>
  );

// Orders

export const OrdersScreen = ({ store }: WithStore) => {
  const active = store.orders.filter(store.isActive);
  const past = store.orders.filter((order) => !store.isActive(order));
  const row = (order: Order) => (
    <item
      id={`order-${order.id}`} title={`Order ${order.id}`}
      subtitle={order.items.map((item) => item.drink.name).join(", ")} detail={steps[store.step(order)]}
      get={`/orders/${order.id}`} open="push" loading-title={`Order ${order.id}`}
    />
  );
  return (
    <screen title="Orders" title-display="large">
      {store.orders.length === 0 ? (
        <empty title="No orders yet" message="Place one from the menu." icon="receipt" />
      ) : (
        <list>
          {active.length > 0 && <section id="active" header="In progress">{active.map(row)}</section>}
          {past.length > 0 && <section id="past" header="Past">{past.map(row)}</section>}
        </list>
      )}
    </screen>
  );
};

type WithOrder = WithStore & { order: Order };

/** Asks for itself every two seconds, until the order is done. */
export const Progress = ({ store, order }: WithOrder) => {
  const step = store.step(order);
  const polling = store.isActive(order)
    ? ({ get: `/orders/${order.id}/progress`, target: "this", trigger: "every 2s" } as const)
    : {};
  return <order-progress id="progress" step={step} label={steps[step]} {...polling} />;
};

export const OrderScreen = ({ store, order }: WithOrder) => (
  <screen title={`Order ${order.id}`} title-display="inline">
    <toolbar>
      <menu placement="primary" label="More" icon="more">
        <button label="Delete order" icon="trash" role="destructive" delete={`/orders/${order.id}`} confirm="Delete this order?" />
      </menu>
    </toolbar>
    <list>
      <section>
        <Progress store={store} order={order} />
      </section>
      <section header="Drinks">
        {order.items.map((item) => (
          <item title={item.drink.name} subtitle={`${describe(item)} · for ${item.name}`} detail={money(itemPrice(item))} />
        ))}
        <item title="Total" detail={money(total(order.items))} />
      </section>
    </list>
  </screen>
);

// Account

export const AccountScreen = ({ store }: WithStore) => (
  <screen title="Account" title-display="large">
    <list>
      <section>
        <item title="Loyalty card" subtitle="Show this at the counter" icon="card" get="/account/card" open="cover" />
      </section>
      <section header="Notifications">
        <toggle name="offers" label="Offers" value={store.settings.offers} post="/account/settings" />
        <toggle name="receipts" label="Email receipts" value={store.settings.receipts} post="/account/settings" />
      </section>
      <section header="A component this app version lacks">
        <loyalty-map>
          <fallback>
            <text tone="secondary">Update the app to see shops on a map.</text>
          </fallback>
        </loyalty-map>
      </section>
      <section>
        <item title="About" icon="info" get="/account/about" open="push" loading-title="About" />
      </section>
    </list>
  </screen>
);

export const CardScreen = () => (
  <screen title="Loyalty card" title-display="inline">
    <toolbar>
      <button placement="cancel" label="Done" close="sheet" />
    </toolbar>
    <column spacing={16} align="center" padding={24}>
      <icon name="card" size="large" tone="accent" />
      <text style="title">7 of 10 stamps</text>
      <progress value={0.7} />
      <text tone="secondary">Three more drinks until a free one.</text>
    </column>
  </screen>
);

export const AboutScreen = () => (
  <screen title="About" title-display="inline">
    <column spacing={12} padding={20}>
      <text>Every screen here came from a server as XML, and was drawn with native components.</text>
      <button label="Read about htmx" get="https://htmx.org" open="browser" />
    </column>
  </screen>
);
