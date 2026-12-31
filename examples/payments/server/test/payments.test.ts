import assert from "node:assert/strict";
import type { Server } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, beforeEach, test } from "node:test";
import Stripe from "stripe";
import { shop } from "../src/app.tsx";
import { FakeStripe } from "./fake-stripe.ts";

const webhookSecret = "whsec_fake";
const fake = new FakeStripe();
let stripe: Stripe;
let server: Server;
let base: string;
let accepted: string[] = [];

before(async () => {
  stripe = new Stripe("sk_test_fake", { host: "127.0.0.1", port: await fake.start(), protocol: "http", telemetry: false });
  const app = shop({ stripe, publishableKey: "pk_test_fake", webhookSecret, accept: ({ id }) => accepted.push(id) });
  server = await app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(() => {
  server.close();
  fake.stop();
});
beforeEach(() => {
  accepted = [];
  fake.creations = [];
});

async function send(method: string, path: string, form?: Record<string, string>, shopper = "ann") {
  const response = await fetch(base + path, { method, headers: { Cookie: `shopper=${shopper}` }, body: form && new URLSearchParams(form) });
  return { status: response.status, headers: response.headers, xml: await response.text() };
}

const order = (cart: string, more: Record<string, string> = {}) => send("POST", "/orders", { cart, quantity: "2", ...more });
const pathOf = ({ headers }: { headers: Headers }) => headers.get("nav-open")!.replace("push ", "");
const intentIn = (xml: string) => /client-secret="(pi_\d+)_secret_x"/.exec(xml)![1];

/** An order whose payment sheet is open. */
async function checkOut(cart: string) {
  const path = pathOf(await order(cart));
  return { path, id: path.split("/")[2], intent: intentIn((await send("GET", path)).xml) };
}

function notify(intent: string, { secret = webhookSecret, type = "payment_intent.succeeded" } = {}) {
  const payload = JSON.stringify({ id: "evt_1", object: "event", type, data: { object: { id: intent, object: "payment_intent" } } });
  const signature = stripe.webhooks.generateTestHeaderString({ payload, secret });
  return fetch(`${base}/stripe/webhook`, { method: "POST", headers: { "Stripe-Signature": signature }, body: payload });
}

test("a new guest gets a cookie", async () => {
  const response = await fetch(base);
  assert.equal(response.status, 401);
  assert.match(response.headers.get("set-cookie")!, /^shopper=[\w-]{36};/);
  assert.equal(await response.text(), '<app href="/shop"/>');
});

test("the server decides the amount", async () => {
  const path = pathOf(await order("amount", { amount: "1", price: "1" }));
  assert.equal(new URLSearchParams(fake.creations[0].body).get("amount"), "2900");
  const { xml, headers } = await send("GET", path);
  assert.match(xml, /label="Pay \$29\.00"/);
  assert.match(xml, /publishable-key="pk_test_fake"/);
  assert.doesNotMatch(xml, /sk_test/);
  // So the app keeps no copy of the client secret.
  assert.equal(headers.get("cache-control"), "no-cache");
  for (const quantity of ["0", "-1", "1.5", "11", "x"]) assert.equal((await order("amount", { quantity })).status, 422);
});

test("a second tap gets the same order and payment", async () => {
  const [first, second] = await Promise.all([order("twice"), order("twice")]);
  assert.equal(pathOf(first), pathOf(second));
  assert.equal(pathOf(await order("twice")), pathOf(first));
  assert.equal(new Set(fake.creations.map(({ key }) => key)).size, 1);
  assert.equal([...fake.intents.values()].filter(({ metadata }) => pathOf(first).endsWith(metadata.order)).length, 1);
});

test("an answer from Stripe that gets lost makes no second payment", async () => {
  const before = fake.intents.size;
  fake.loseAnswers = 1;
  assert.equal((await order("lost")).status, 204);
  assert.equal(fake.creations.length, 2);
  assert.equal(fake.intents.size, before + 1);
});

test("the order counts only once Stripe says it is paid", async () => {
  const { path, id, intent } = await checkOut("paid");
  assert.equal((await send("POST", `${path}/payment`)).status, 402);
  assert.deepEqual(accepted, []);

  fake.pay(intent);
  const paid = await send("POST", `${path}/payment`);
  assert.equal(paid.status, 200);
  assert.match(paid.xml, /title="Paid"/);
  assert.doesNotMatch(paid.xml, /payment-button/);
  assert.equal(paid.headers.get("cache-group-invalidation"), '"shop"');

  await Promise.all([send("POST", `${path}/payment`), notify(intent), notify(intent)]);
  assert.deepEqual(accepted, [id]);
  // Sending the same form again leads to the order that is paid.
  assert.equal(pathOf(await order("paid")), path);
  assert.match((await send("GET", path)).xml, /title="Paid"/);
});

test("a payment of another amount is not accepted", async () => {
  const { path, intent } = await checkOut("less");
  fake.pay(intent);
  fake.intents.get(intent)!.amount_received = 1;
  assert.equal((await send("POST", `${path}/payment`)).status, 500);
  assert.deepEqual(accepted, []);
});

test("a payment that fails can be tried again", async () => {
  const { path, id, intent } = await checkOut("declined");
  fake.intents.get(intent)!.last_payment_error = { type: "card_error", message: "Your card has insufficient funds." };
  const failed = await send("POST", `${path}/payment`);
  assert.equal(failed.status, 402);
  assert.match(decodeURIComponent(failed.headers.get("nav-message")!), /^danger Your card has insufficient funds\.$/);
  assert.equal(intentIn(failed.xml), intent);

  fake.intents.get(intent)!.last_payment_error = { type: "api_error", message: "For developers" };
  assert.doesNotMatch(decodeURIComponent((await send("POST", `${path}/payment`)).headers.get("nav-message")!), /developers/);

  fake.pay(intent);
  assert.equal((await send("POST", `${path}/payment`)).status, 200);
  assert.deepEqual(accepted, [id]);
});

test("a step at the bank that isn't done yet, or takes long", async () => {
  const { path, intent } = await checkOut("bank");
  fake.intents.get(intent)!.status = "requires_action";
  const waiting = await send("POST", `${path}/payment`);
  assert.equal(waiting.status, 402);
  assert.match(waiting.xml, /payment-button/);

  fake.intents.get(intent)!.status = "processing";
  const processing = await send("POST", `${path}/payment`);
  assert.equal(processing.status, 200);
  assert.match(processing.xml, /Waiting for your bank/);
  assert.doesNotMatch(processing.xml, /payment-button/);
  assert.deepEqual(accepted, []);
});

test("the webhook accepts an order when the app never came back", async () => {
  const { path, id, intent } = await checkOut("closed");
  fake.pay(intent);
  assert.equal((await notify(intent)).status, 200);
  assert.deepEqual(accepted, [id]);
  assert.match((await send("GET", path)).xml, /title="Paid"/);
});

test("the webhook needs Stripe's signature, and asks Stripe too", async () => {
  const { intent } = await checkOut("forged");
  // Signed, but Stripe says that nothing is paid.
  assert.equal((await notify(intent)).status, 200);
  assert.deepEqual(accepted, []);
  fake.pay(intent);
  assert.equal((await notify(intent, { secret: "whsec_other" })).status, 400);
  assert.equal((await fetch(`${base}/stripe/webhook`, { method: "POST", body: "{}" })).status, 400);
  assert.deepEqual(accepted, []);
  assert.equal((await notify("pi_unknown")).status, 200);
});

test("nobody sees someone else's order", async () => {
  const { path } = await checkOut("mine");
  for (const [method, url] of [["GET", path], ["POST", `${path}/payment`]]) {
    const { status, xml } = await send(method, url, undefined, "bob");
    assert.equal(status, 404);
    assert.doesNotMatch(xml, /secret/);
  }
});
