---
title: Taking payments
---

A payment service's own library shows the card fields, Apple Pay and Google Pay, and sends what the user enters straight to
that service. Your component opens it. Your server says what the order costs, and asks the service whether it was paid.

This guide uses [Stripe](https://docs.stripe.com/payments/accept-a-payment). [The example](../examples/payments) is a shop
with a server and an iPhone app. Its server is tested against a stand-in for Stripe, and its app was run with the same, but Stripe's sheet was not
opened. The code below for the other clients was only compiled or analyzed. So none of it has made a payment with Stripe itself. Do that in a
[sandbox](https://docs.stripe.com/sandboxes) before you rely on it.

## May you use it?

The stores decide by what you sell, not by how you build it. Their rules change often and differ by country, so read them
before you begin. This is how they were in December 2026:

| You sell | iPhone and iPad | Android |
| --- | --- | --- |
| Things and services used outside the app: coffee, clothes, a ride, a ticket | A payment service or Apple Pay. In-app purchase is **not allowed**. | A payment service or Google Pay. Google Play's billing is **not allowed**. |
| What is used in the app: features, content, subscriptions, credits | [In-app purchase](https://developer.apple.com/in-app-purchase/) | [Google Play's billing](https://developer.android.com/google/play/billing) |
| A live lesson or consultation between two people | Either | A payment service, if it can't be watched again |

- Apple: [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase), 3.1.1 for what needs
  in-app purchase, 3.1.3 for what doesn't, and 4.9 for Apple Pay. A live session with more than one customer needs in-app purchase.
- Google: [the payments policy](https://support.google.com/googleplay/android-developer/answer/9858738), and
  [what it covers](https://support.google.com/googleplay/android-developer/answer/10281818).
- **Exceptions for digital goods.** Apps in the United States store may link to other ways to pay, and other countries
  have programs to join (3.1.1(a)). Google doesn't require its billing for
  [users in the United States](https://support.google.com/googleplay/android-developer/answer/15582165), and has programs with rules and fees
  there and in [other countries](https://support.google.com/googleplay/android-developer/answer/10281818). Courts are still changing both.
- **Donations** have rules of their own at Apple: 3.2.1(vi) and 3.2.2(iv).

Both also ask what your app collects. Card details that only the payment service gets need not be declared, but what someone bought may
have to be: see [Apple's page](https://developer.apple.com/app-store/app-privacy-details/) and
[Google's](https://support.google.com/googleplay/android-developer/answer/10787469). The service's library counts as part of your app.
For Apple Pay, show what is bought and the total before the user pays.

This guide is for the first row. In-app purchase and Google Play's billing need other code: a component for the store's own
library, and a server that checks the purchase with the store.

## How it goes

1. **Check out** sends the form. The server works out the price, saves an order, and makes a `PaymentIntent` at Stripe: one
   payment, of a fixed amount. It answers with `Nav-Open` to the order's screen.
2. That screen has a `<payment-button>` with the payment's client secret. A tap opens Stripe's sheet.
3. The user pays there, and does what their bank asks for. **Card numbers go from the sheet to Stripe.** They are never in your
   markup, in a form or on your server.
4. The component runs its `post`, which only says "look again". The server asks Stripe, and accepts the order if it is paid.
5. Stripe also calls the server's webhook, for when the app was closed between 3 and 4. It does the same as step 4.

```xml
<payment-button id="pay" label="Pay $29.00" merchant="Bean Shop" publishable-key="pk_test_…" client-secret="pi_…_secret_…"
                post="/orders/7/payment"/>
```

The publishable key is not a secret. The client secret lets its holder pay for this one order and see its status, so show it only to
the customer, over `https`. Don't log it, don't put it in an address, and give the screen no `cache`, so that the app keeps no copy. The
[inspector](https://github.com/mtwichel/hyper_native#see-the-requests) shows markup, so leave it out here.

## The server

All of it is in [app.tsx](../examples/payments/server/src/app.tsx). These are the parts that matter.

**The server decides the amount.** The form has a quantity, never a price:

```tsx
app.post("/orders", async ({ user, form }) => {
  const order = findOrMake(user, form.get("cart"), Number(form.get("quantity")));   // checked first
  if (!order.intent) {
    const intent = await stripe.paymentIntents.create(
      { amount: order.amount, currency: "usd", allowed_payment_method_types: ["card"], metadata: { order: order.id } },
      { idempotencyKey: order.id },
    );
    order.intent = intent.id;
  }
  return reply(undefined, { open: `push /orders/${order.id}` });
});
```

Apple Pay and Google Pay count as `card`. Without that line Stripe offers whatever your account has turned on, and some of
those take days to arrive.

**A second tap can't charge twice.** Four things see to it:

- A control ignores taps while its request runs, and the component does while the sheet is open.
- The form has a `<hidden name="cart">` with a random value. Sending it again, such as after a lost connection, finds the same order. In a
  database, a unique index makes that hold for two requests at once.
- The order's id is the [idempotency key](https://docs.stripe.com/api/idempotent_requests), so Stripe makes one payment however
  often it is asked. Stripe forgets a key after a day or more, so save the payment's id with the order.
- One `PaymentIntent` can only be paid once.

**Only Stripe's word counts.** The app's `post`, the webhook and the order's own screen all use this:

```ts
async function check(order: Order) {
  const intent = await stripe.paymentIntents.retrieve(order.intent!);
  if (intent.status === "succeeded" && !order.isPaid) {
    if (intent.amount_received !== order.amount || intent.currency !== currency) throw new Error("…");
    order.isPaid = true;   // in a database: UPDATE … WHERE NOT is_paid, and go on only if that changed a row
    accept?.(order);
  }
  return intent;
}
```

**The webhook** checks [Stripe's signature](https://docs.stripe.com/webhooks#verify-official-libraries) over the bytes as they arrived. So it is
middleware, which gets them before anything is parsed, and needs no signed-in user:

```ts
app.use(async (request, next) => {
  if (request.method !== "POST" || request.url.pathname !== "/stripe/webhook") return next();
  let event: Stripe.Event;
  try {
    event = stripe.webhooks.constructEvent(request.bytes, request.headers["stripe-signature"] ?? "", webhookSecret);
  } catch {
    return { status: 400, headers: {} };
  }
  // … find the order by the payment's id, and check(order)
  return { status: 200, headers: {} };
});
```

An event can come twice, late or in another order. That does no harm here, since it only says which order to look at. If `check` fails, the
answer is a 500, and Stripe tries again later. Stripe wants an answer quickly, so do slow work such as sending mail afterwards.

## What can happen

| Stripe says | The server answers |
| --- | --- |
| `succeeded` | The order's screen as paid. |
| `requires_payment_method` | 402 with the same screen and a `message`: the card was declined, or nothing was paid. The button is still there, and the same payment can be tried again with another card. |
| `requires_action` | The same. The bank still waits for the user, who taps Pay to go on. |
| `processing` | A screen that says so. The order counts when the webhook comes. Cards don't do this, but bank debits do. |
| `canceled` | A screen that sends the user back to check out again. |

- **Another step**, such as approving the payment in the bank's app (3-D Secure), is part of Stripe's sheet. It may leave the app, so the app needs a URL
  scheme to come back to, and has to pass that address on to Stripe.
- **A declined card** is shown in the sheet too, where the user can try another. Stripe words `last_payment_error.message` for customers only
  if its `type` is `card_error`. Don't show the others.
- **Closing the sheet** sends nothing. After an error the component does ask the server, since an earlier try may have gone through.
- **A refund** is made [at Stripe](https://docs.stripe.com/refunds), and the payment stays `succeeded`. To show one, listen for `charge.refunded`.

## SwiftUI

Add the package `https://github.com/stripe/stripe-ios-spm` with the product `StripePaymentSheet`. It works on iPhone and iPad, and not in a Mac app
like the coffee shop's. The view is [PaymentButton.swift](../examples/payments/ios/App/PaymentButton.swift), registered with `handlesTaps`:

```swift
registry.component("payment-button", handlesTaps: true) { node in
  PaymentButton(
    label: node.string("label") ?? "Pay", merchant: node.string("merchant") ?? "",
    publishableKey: node.string("publishable-key") ?? "", clientSecret: node.string("client-secret") ?? "",
    isBusy: node.isBusy, onFinish: node.perform)
}
```

For the way back from a bank, add a URL scheme to `Info.plist`, use it in `configuration.returnURL`, and pass the address on. Stripe
doesn't support universal links for this:

```swift
HyperView(url: url, registry: .payments, controller: hyper)
  .onOpenURL { if !StripeAPI.handleURLCallback(with: $0) { hyper.open($0) } }
```

**Apple Pay** needs a paid developer account. [Register a merchant id](https://docs.stripe.com/apple-pay?platform=ios#merchantid), upload the
certificate that Stripe asks for, and add the Apple Pay capability in Xcode. Then set `configuration.applePay`. In the example, that is the
build setting `APPLE_MERCHANT_ID`, and without it the sheet has only cards.

## Compose

Add `com.stripe:stripe-android` (24.3.0 here), and this to `<application>` in the manifest, for Google Pay:

```xml
<meta-data android:name="com.google.android.gms.wallet.api.enabled" android:value="true" />
```

```kotlin
component("payment-button", handlesTaps = true) { node ->
    PaymentButton(
        label = node.string("label").orEmpty(), merchant = node.string("merchant").orEmpty(),
        publishableKey = node.string("publishable-key").orEmpty(), clientSecret = node.string("client-secret").orEmpty(),
        isBusy = node.isBusy, onFinish = node::perform,
    )
}
```

```kotlin
@Composable
fun PaymentButton(
    label: String, merchant: String, publishableKey: String, clientSecret: String, isBusy: Boolean, onFinish: () -> Unit,
) {
    val context = LocalContext.current
    // Outlives the activity, which Android may end while the sheet is open.
    var isPaying by rememberSaveable { mutableStateOf(false) }
    val finish by rememberUpdatedState(onFinish)
    val sheet = remember {
        PaymentSheet.Builder { result ->
            isPaying = false
            if (result !is PaymentSheetResult.Canceled) finish()
        }
    }.build()
    Button(
        onClick = {
            isPaying = true
            PaymentConfiguration.init(context, publishableKey)
            val googlePay = PaymentSheet.GooglePayConfiguration(
                environment = PaymentSheet.GooglePayConfiguration.Environment.Test, countryCode = "US",
            )
            sheet.presentWithPaymentIntent(
                clientSecret, PaymentSheet.Configuration.Builder(merchant).googlePay(googlePay).build(),
            )
        },
        enabled = !isPaying && !isBusy,
        modifier = Modifier.fillMaxWidth(),
    ) { Text(label) }
}
```

Stripe's library brings its own way back from a bank. **Google Pay** can only be tried on a real phone. Before going live, use
`Environment.Production` and [ask Google for access](https://developers.google.com/pay/api/android/guides/test-and-deploy/request-prod-access).

## Flutter

Add [`flutter_stripe`](https://pub.dev/packages/flutter_stripe), which wraps the two libraries above. Its page lists what the projects need: on Android a
`FlutterFragmentActivity` and an AppCompat theme, and on iOS a URL scheme. Apple Pay and Google Pay need what they need above.

```dart
registry.component(
  'payment-button',
  handlesTaps: true,
  (context, node) => PaymentButton(
    label: node.string('label') ?? 'Pay',
    merchant: node.string('merchant') ?? '',
    publishableKey: node.string('publishable-key') ?? '',
    clientSecret: node.string('client-secret') ?? '',
    isBusy: node.isBusy,
    onFinish: node.perform,
  ),
);
```

```dart
class PaymentButton extends StatefulWidget {
  const PaymentButton({
    super.key,
    required this.label,
    required this.merchant,
    required this.publishableKey,
    required this.clientSecret,
    required this.isBusy,
    required this.onFinish,
  });

  final String label, merchant, publishableKey, clientSecret;
  final bool isBusy;
  final VoidCallback onFinish;

  @override
  State<PaymentButton> createState() => _PaymentButtonState();
}

class _PaymentButtonState extends State<PaymentButton> {
  bool _isPaying = false;

  Future<void> _pay() async {
    setState(() => _isPaying = true);
    try {
      Stripe.publishableKey = widget.publishableKey;
      Stripe.urlScheme = 'payments-example';
      // Needs the merchant id from Apple. Without one, leave out this line and `applePay`.
      Stripe.merchantIdentifier = 'merchant.com.example.shop';
      await Stripe.instance.applySettings();
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: widget.clientSecret,
          merchantDisplayName: widget.merchant,
          returnURL: 'payments-example://stripe-redirect',
          applePay: const PaymentSheetApplePay(merchantCountryCode: 'US'),
          googlePay: const PaymentSheetGooglePay(merchantCountryCode: 'US', testEnv: true),
        ),
      );
      await Stripe.instance.presentPaymentSheet();
    } on StripeException catch (exception) {
      if (exception.error.code == FailureCode.Canceled) return;
    } finally {
      if (mounted) setState(() => _isPaying = false);
    }
    widget.onFinish();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(onPressed: _isPaying || widget.isBusy ? null : _pay, child: Text(widget.label)),
  );
}
```

For the web, the package has only experimental support, without this sheet.

## The web

Add [`@stripe/stripe-js`](https://docs.stripe.com/sdks/stripejs-versioning), which loads Stripe's script from Stripe, as it has to be. There is no sheet: the
fields are in the page, each in a frame of Stripe's own, so your page can't read them.

```ts
import { loadStripe } from "@stripe/stripe-js";
import { h, type Component } from "hyper-native-web";

/** Keeps its element, so that an answer from the server doesn't empty the card fields. */
export const paymentButton: Component = (node) => {
  const fields = h("div");
  const button = h("button", { type: "button", class: "h-button h-primary", disabled: true });
  let pay: (() => Promise<void>) | undefined;
  let isPaying = false;
  const update = () => {
    button.textContent = node.string("label") ?? "Pay";
    button.disabled = !pay || isPaying || node.isBusy;
  };

  void loadStripe(node.string("publishable-key") ?? "").then((stripe) => {
    if (!stripe) return;
    const elements = stripe.elements({ clientSecret: node.string("client-secret") ?? "" });
    elements.create("payment").mount(fields);
    pay = async () => {
      isPaying = true;
      update();
      const { error } = await stripe.confirmPayment({
        elements,
        redirect: "if_required",
        confirmParams: { return_url: location.href },
      });
      isPaying = false;
      update();
      // Stripe marks a field that isn't filled in by itself.
      if (error?.type !== "validation_error") node.perform();
    };
    update();
  });

  button.onclick = () => void pay?.();
  update();
  return { element: h("div", {}, fields, button), update };
};
```

Register it with `{ handlesTaps: true }`. If a bank needs the whole page, it comes back to the order's own address, whose screen asks Stripe
too. Stripe adds the client secret to that address, so keep its query out of your logs: `HyperServer` prints it.

**Apple Pay and Google Pay** show up among the fields where the browser has them. They need `https`, and
[your domain registered at Stripe](https://docs.stripe.com/payments/payment-methods/pmd-registration), for testing too. No Apple merchant id is
needed here. With a Content Security Policy, allow [what Stripe lists](https://docs.stripe.com/security/guide#content-security-policy).

## Try it

You need a Stripe account, and the keys of a sandbox, which have `_test_` in them. The example refuses others. In one terminal, let
[Stripe's CLI](https://docs.stripe.com/webhooks#local-listener) pass events on to your computer. It prints the webhook's secret:

```bash
stripe listen --all-snapshot --forward-to localhost:4200/stripe/webhook
```

Then start the server and the app, each in its own terminal:

```bash
export STRIPE_SECRET_KEY=sk_test_… STRIPE_PUBLISHABLE_KEY=pk_test_… STRIPE_WEBHOOK_SECRET=whsec_…
npm run payments
```

```bash
./examples/payments/ios/run.sh
```

With [test cards](https://docs.stripe.com/testing), any later date and any code, no money moves:

| Card | |
| --- | --- |
| `4242 4242 4242 4242` | Is paid. |
| `4000 0025 0000 3155` | Asks for another step. Approve it once, and refuse it once. |
| `4000 0000 0000 9995` | Is declined. |

Also close the app right after paying, and open it again: the order is paid, because of the webhook. Tap Check out twice, quickly, and
look in Stripe's dashboard: there is one payment.

Apple Pay is tried with a real card in Wallet and your test keys, which
[charges nothing](https://docs.stripe.com/apple-pay#test-apple-pay).

## Another service

The rest stays the same with Adyen, Braintree, Square and others that have a sheet or fields of their own. The component opens it and then calls `perform()`. The server
decides the amount, sends an idempotency key, checks the webhook's signature, and asks the service before it accepts the order. Never build
card fields out of `<text-field>`: then card numbers reach your server, and
[far stricter rules](https://docs.stripe.com/security/guide#validating-pci-compliance) apply to it.
