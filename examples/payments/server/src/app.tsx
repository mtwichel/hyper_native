import { randomUUID } from "node:crypto";
import { HyperServer, reply, type Middleware } from "hyper-native";
import type Stripe from "stripe";

const merchant = "Bean Shop";
const bag = { name: "House blend, 250 g", price: 1450 };
const currency = "usd";

interface Order {
  id: string;
  shopper: string;
  /** From the form it was made with, so that sending that form again finds this order. */
  cart: string;
  quantity: number;
  /** In cents. Nothing the app sends can change it. */
  amount: number;
  /** Stripe's id for the payment, once there is one. */
  intent?: string;
  isPaid: boolean;
}

export interface Options {
  stripe: Stripe;
  publishableKey: string;
  webhookSecret: string;
  /** Runs once for each order that is paid. */
  accept?: (order: Order) => void;
}

export function shop({ stripe, publishableKey, webhookSecret, accept }: Options) {
  // A real shop keeps these in a database, with a unique index on `shopper`, `cart` and `quantity`.
  const orders = new Map<string, Order>();

  function findOrMake(shopper: string, cart: string, quantity: number) {
    for (const order of orders.values()) {
      if (order.shopper === shopper && order.cart === cart && order.quantity === quantity) return order;
    }
    const order: Order = { id: randomUUID(), shopper, cart, quantity, amount: quantity * bag.price, isPaid: false };
    orders.set(order.id, order);
    return order;
  }

  /** Asks Stripe how the payment is going, and accepts the order if the money is there. */
  async function check(order: Order) {
    const intent = await stripe.paymentIntents.retrieve(order.intent!);
    if (intent.status === "succeeded" && !order.isPaid) {
      if (intent.amount_received !== order.amount || intent.currency !== currency) {
        throw new Error(`${intent.id} is not for what order ${order.id} costs.`);
      }
      // Two requests can get here at once. In a database: UPDATE … SET is_paid = true WHERE id = … AND NOT is_paid,
      // and go on only if that changed a row.
      order.isPaid = true;
      accept?.(order);
    }
    return intent;
  }

  const app = new HyperServer<string>({
    auth: {
      // Everyone is a guest, known by a cookie that can't be guessed. With accounts, this is the user.
      user: ({ cookies }) => cookies.shopper,
      signedOut: () => reply(<app href="/shop" />, { cookies: { shopper: { value: randomUUID(), maxAge: 30 * 86400 } } }),
    },
  });

  app.get("/", () => <app href="/shop" />);

  app.get("/shop", () =>
    reply(
      <screen title={merchant}>
        <form id="order" post="/orders">
          <hidden name="cart" value={randomUUID()} />
          <list>
            <item title={bag.name} detail={dollars(bag.price)} />
            <stepper name="quantity" label="Bags" value={1} min={1} max={10} />
          </list>
        </form>
        <button submit="order" label="Check out" style="primary" />
      </screen>,
      { groups: ["shop"] },
    ));

  app.post("/orders", async ({ user, form }) => {
    const quantity = Number(form.get("quantity"));
    const cart = form.get("cart");
    if (!cart || !Number.isInteger(quantity) || quantity < 1 || quantity > 10) {
      return reply(undefined, { status: 422, message: { tone: "danger", text: "Choose 1 to 10 bags." } });
    }
    const order = findOrMake(user, cart, quantity);
    if (!order.intent) {
      const intent = await stripe.paymentIntents.create(
        {
          amount: order.amount,
          currency,
          // Apple Pay and Google Pay count as cards. Others, such as bank debits, can take days.
          allowed_payment_method_types: ["card"],
          metadata: { order: order.id },
        },
        // The same key gives the same payment, however often this runs.
        { idempotencyKey: order.id },
      );
      order.intent = intent.id;
    }
    return reply(undefined, { open: `push /orders/${order.id}` });
  });

  /** Undefined if it is not there, or someone else's. */
  const find = (id: string, user: string) => {
    const order = orders.get(id);
    return order?.shopper === user && order.intent ? order : undefined;
  };
  const missing = () => reply(<screen title="Order"><empty icon="receipt" title="No such order" /></screen>, { status: 404 });

  // Has no `cache`, so the app keeps no copy of the client secret.
  app.get("/orders/:id", async ({ params, user }) => {
    const order = find(params.id, user);
    return order ? orderScreen(order, await check(order)) : missing();
  });

  // The app says that something happened. What happened, only Stripe can say.
  app.post("/orders/:id/payment", async ({ params, user }) => {
    const order = find(params.id, user);
    if (!order) return missing();
    const intent = await check(order);
    const screen = orderScreen(order, intent);
    if (order.isPaid) return reply(screen, { invalidates: ["shop"], message: { tone: "success", text: "Paid. Thank you!" } });
    if (intent.status === "processing") return screen;
    return reply(screen, { status: 402, message: { tone: "danger", text: reason(intent) } });
  });

  function orderScreen(order: Order, intent: Stripe.PaymentIntent) {
    return (
      <screen title="Your order">
        <list>
          <item title={bag.name} subtitle={`${order.quantity} × ${dollars(bag.price)}`} detail={dollars(order.amount)} />
        </list>
        {order.isPaid ? (
          <banner tone="success" icon="check" title="Paid" message="We are packing your beans." />
        ) : intent.status === "processing" ? (
          <banner icon="info" title="Waiting for your bank" message="We start on your order once the payment arrives." />
        ) : intent.status === "canceled" ? (
          <banner tone="danger" title="This payment was canceled" message="Refresh the shop, and check out again." />
        ) : (
          <payment-button
            id="pay"
            label={`Pay ${dollars(order.amount)}`}
            merchant={merchant}
            publishable-key={publishableKey}
            client-secret={intent.client_secret!}
            post={`/orders/${order.id}/payment`}
          >
            <fallback><text tone="warning">Update the app to pay.</text></fallback>
          </payment-button>
        )}
      </screen>
    );
  }

  /** Stripe tells the server too, so an order also counts when the app was closed right after paying. */
  const webhook: Middleware = async (request, next) => {
    if (request.method !== "POST" || request.url.pathname !== "/stripe/webhook") return next();
    let event: Stripe.Event;
    try {
      // Signs the bytes as they came, so nothing may parse them first.
      event = stripe.webhooks.constructEvent(request.bytes, request.headers["stripe-signature"] ?? "", webhookSecret);
    } catch {
      return { status: 400, headers: {} };
    }
    if (event.type.startsWith("payment_intent.")) {
      const { id } = event.data.object as Stripe.PaymentIntent;
      // An event can come twice, or late. So it only says which order to look at.
      const order = [...orders.values()].find((each) => each.intent === id);
      if (order) await check(order);
    }
    return { status: 200, headers: {} };
  };
  app.use(webhook);

  return app;
}

/** Stripe words the message of a card error for the customer. Others are for developers. */
function reason({ status, last_payment_error: error }: Stripe.PaymentIntent) {
  if (status === "requires_action") return "Your bank still has to approve this. Tap Pay to go on.";
  return error?.type === "card_error" && error.message ? error.message : "The payment didn’t go through. You have not been charged.";
}

const dollars = (cents: number) => `$${(cents / 100).toFixed(2)}`;
