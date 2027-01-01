import Stripe from "stripe";
import { shop } from "./app.tsx";

const { STRIPE_SECRET_KEY, STRIPE_PUBLISHABLE_KEY, STRIPE_WEBHOOK_SECRET, PORT = "4200", HOST } = process.env;
if (!STRIPE_SECRET_KEY || !STRIPE_PUBLISHABLE_KEY || !STRIPE_WEBHOOK_SECRET) {
  throw new Error("Set STRIPE_SECRET_KEY, STRIPE_PUBLISHABLE_KEY and STRIPE_WEBHOOK_SECRET. See docs/payments.md.");
}
// This is an example, so it must not take real money.
if (!/^[sr]k_test_/.test(STRIPE_SECRET_KEY) || !STRIPE_PUBLISHABLE_KEY.startsWith("pk_test_")) {
  throw new Error("Use the keys of a sandbox, which have _test_ in them.");
}

const app = shop({
  stripe: new Stripe(STRIPE_SECRET_KEY),
  publishableKey: STRIPE_PUBLISHABLE_KEY,
  webhookSecret: STRIPE_WEBHOOK_SECRET,
  accept: (order) => console.log(`Order ${order.id} is paid`),
});
await app.listen(Number(PORT), HOST);
console.log(`Bean shop at http://localhost:${PORT}`);
