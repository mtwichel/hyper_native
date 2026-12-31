import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";

interface Intent {
  id: string;
  object: "payment_intent";
  amount: number;
  amount_received: number;
  currency: string;
  status: string;
  client_secret: string;
  metadata: Record<string, string>;
  last_payment_error: { type: string; message: string } | null;
}

/** The two calls that the shop makes, with Stripe's rules for idempotency keys. It is not Stripe. */
export class FakeStripe {
  readonly intents = new Map<string, Intent>();
  /** Each request to create a payment, whether or not it made a new one. */
  creations: { key: string; body: string }[] = [];
  /** Answers that get lost on the way back, after the work was done. */
  loseAnswers = 0;
  private answers = new Map<string, { body: string; intent: Intent }>();
  private server!: Server;

  async start() {
    this.server = createServer(async (request, response) => {
      const chunks: Buffer[] = [];
      for await (const chunk of request) chunks.push(chunk);
      const body = Buffer.concat(chunks).toString();
      const send = (status: number, value: unknown) =>
        response.writeHead(status, { "Content-Type": "application/json" }).end(JSON.stringify(value));
      const refuse = (status: number, type: string) => send(status, { error: { type, message: type } });

      if (request.headers.authorization !== "Bearer sk_test_fake") return refuse(401, "invalid_request_error");
      if (request.method === "POST" && request.url === "/v1/payment_intents") {
        const key = String(request.headers["idempotency-key"]);
        this.creations.push({ key, body });
        const earlier = this.answers.get(key);
        if (earlier && earlier.body !== body) return refuse(400, "idempotency_error");
        const intent = earlier?.intent ?? this.create(new URLSearchParams(body));
        this.answers.set(key, { body, intent });
        if (this.loseAnswers-- > 0) return request.socket.destroy();
        return send(200, intent);
      }
      const id = /^\/v1\/payment_intents\/(\w+)$/.exec(request.url ?? "")?.[1];
      const intent = request.method === "GET" && this.intents.get(id ?? "");
      return intent ? send(200, intent) : refuse(404, "invalid_request_error");
    });
    await new Promise<void>((resolve) => this.server.listen(0, "127.0.0.1", resolve));
    return (this.server.address() as AddressInfo).port;
  }

  stop() {
    this.server.closeAllConnections();
    this.server.close();
  }

  private create(form: URLSearchParams) {
    const id = `pi_${this.intents.size + 1}`;
    const intent: Intent = {
      id, object: "payment_intent", amount: Number(form.get("amount")), amount_received: 0,
      currency: form.get("currency")!, status: "requires_payment_method", client_secret: `${id}_secret_x`,
      metadata: { order: form.get("metadata[order]")! }, last_payment_error: null,
    };
    this.intents.set(id, intent);
    return intent;
  }

  /** What the customer does in Stripe's sheet. */
  pay(id: string) {
    const intent = this.intents.get(id)!;
    Object.assign(intent, { status: "succeeded", amount_received: intent.amount, last_payment_error: null });
  }
}
