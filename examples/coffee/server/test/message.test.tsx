import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { HyperServer, reply, type Message } from "hyper-native";

test("a response can open the browser, at any address", async () => {
  const app = new HyperServer();
  app.post("/connect", () => reply(undefined, { close: "sheet", open: "browser https://example.com/café?q=a b" }));
  const server = await app.listen(0);
  try {
    const { port } = server.address() as AddressInfo;
    const { headers } = await fetch(`http://127.0.0.1:${port}/connect`, { method: "POST" });
    assert.equal(headers.get("nav-open"), "browser https://example.com/caf%C3%A9?q=a b");
    assert.equal(headers.get("nav-close"), "sheet");
  } finally {
    server.close();
  }
});

test("a message can have any text", async () => {
  const messages: Message[] = ["Café 🎉, 100%\r\nSet-Cookie: x=1", { text: "Sent", tone: "success" }, "half \ud83c"];
  const app = new HyperServer();
  app.get("/:n", ({ params }) => reply(undefined, { status: 409, message: messages[Number(params.n)] }));
  const server = await app.listen(0);
  try {
    const { port } = server.address() as AddressInfo;
    const header = async (n: number) => (await fetch(`http://127.0.0.1:${port}/${n}`)).headers.get("nav-message");
    assert.equal(await header(0), "Caf%C3%A9%20%F0%9F%8E%89%2C%20100%25%0D%0ASet-Cookie%3A%20x%3D1");
    assert.equal(await header(1), "success Sent");
    assert.equal(await header(2), "half%20%EF%BF%BD");
  } finally {
    server.close();
  }
});

test("a response can ask for a haptic and a sound", async () => {
  const app = new HyperServer();
  app.post("/pay", () => reply(undefined, { haptic: "success", sound: "paid" }));
  const server = await app.listen(0);
  try {
    const { port } = server.address() as AddressInfo;
    const { headers } = await fetch(`http://127.0.0.1:${port}/pay`, { method: "POST" });
    assert.equal(headers.get("hyper-haptic"), "success");
    assert.equal(headers.get("hyper-sound"), "paid");
  } finally {
    server.close();
  }
});
