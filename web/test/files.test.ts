import { page } from "./setup.ts";
import assert from "node:assert/strict";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { AddressInfo } from "node:net";
import { beforeEach, test, type TestContext } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { fetchTransport, mount, Registry } from "../src/index.ts";
import { HyperApp } from "../src/core/app.ts";
import type { Request } from "../src/core/transport.ts";
import { FakeServer } from "./fake-server.ts";

for (const name of ["XMLHttpRequest", "FormData", "File"]) {
  Object.defineProperty(globalThis, name, { value: (page.window as any)[name], configurable: true, writable: true });
}

let server: FakeServer;
let app: HyperApp;
let last: Request;
beforeEach(() => void (server = new FakeServer().on("GET /", '<app href="/home"/>')));

const transport = (request: Request) => {
  last = request;
  return server.send(request);
};
async function start(screen: string, restoring?: string) {
  server.on("GET /home", screen);
  app = new HyperApp({ home: new URL("http://shop.test/"), transport, inputs: new Registry().inputs, catalogs: [] });
  await app.start({ restoring });
}
const visible = () => app.visibleScreen!;
const find = (id: string) => visible().content!.first((element) => element.id === id)!;
const tap = (id: string) => app.tap(find(id), visible());
const file = (size = 3, name = "a.png") => new File([new Uint8Array(size)], name, { type: "image/png" });
const sent = () => [...(last.body as FormData)].map(([name, value]) => (typeof value === "string" ? `${name}=${value}` : `${name}:${value.name}`));

const form = (attributes = "", field = "") => `<screen title="Home"><form id="f" post="/send" ${attributes}>
  <text-field id="note" name="note" value="hi"/><multi-picker name="tag" value="a&#10;b"/><file-field id="photo" name="photo" max-size="2500000" ${field}/></form>
  <button id="send" submit="f"/></screen>`;

test("a form with a file input is sent as multipart", async () => {
  await start(form());
  server.on("POST /send", "", { status: 204 });
  await tap("send");
  assert.deepEqual(sent(), ["note=hi", "tag=a", "tag=b"]);
  app.pick(file(), find("photo"), visible());
  assert.equal(app.value(find("photo"), visible()), "a.png");
  await tap("send");
  assert.deepEqual(sent(), ["note=hi", "tag=a", "tag=b", "photo:a.png"]);
  assert.equal(last.headers["Content-Type"], undefined);
});

test("a file that is too large is refused, with a message", async () => {
  await start(form());
  app.pick(file(2_500_001), find("photo"), visible());
  assert.equal(visible().errorMessage, "That file is too large. Choose one of at most 2.5 MB.");
  assert.equal(visible().files.size, 0);
  app.pick(file(2_500_000), find("photo"), visible());
  assert.equal(visible().files.size, 1);
});

test("a 413 has a message of its own, and keeps the form", async () => {
  await start(form());
  server.on("POST /send", "<html/>", { status: 413, "content-type": "text/html" });
  app.pick(file(), find("photo"), visible());
  await tap("send");
  assert.equal(visible().errorMessage, "That is too large to send.");
  assert.equal(visible().files.size, 1);
});

test("a file stays chosen after an error and a refresh, but is never saved", async () => {
  await start(form());
  server.on("POST /send", form("", 'error="Blurred"'), { status: 422 });
  app.pick(file(), find("photo"), visible());
  await tap("send");
  assert.equal(find("photo").get("error"), "Blurred");
  assert.equal(app.value(find("photo"), visible()), "a.png");
  await app.load(visible());
  app.enter("new", find("note"), visible());
  await tap("send");
  assert.deepEqual(sent(), ["note=new", "tag=a", "tag=b", "photo:a.png"]);
  await app.load(visible());
  app.enter("newer", find("note"), visible());
  assert.match(app.save()!, /newer/);
  assert.doesNotMatch(app.save()!, /a\.png/);
  server.on("POST /send", form());
  await tap("send");
  assert.equal(visible().files.size, 0);
});

test("asking while the form is filled in sends only the name", async () => {
  await start(form('trigger="change"'));
  server.on("POST /send", "", { status: 204 });
  app.pick(file(), find("photo"), visible());
  await wait(10);
  assert.equal(last.body, "note=hi&tag=a&tag=b&photo=a.png");
});

test("an input can save its file by itself", async () => {
  await start('<screen title="Home"><file-field id="photo" name="photo" post="/photo"/></screen>');
  server.on("POST /photo", "", { status: 204 });
  app.pick(file(), find("photo"), visible());
  await wait(10);
  assert.deepEqual(sent(), ["photo:a.png"]);
});

test("choosing a file asks before it is lost, and taking it away does not", async () => {
  await start(form('guard="Sure?"'));
  app.pick(file(), find("photo"), visible());
  assert.equal(app.isGuarded, true);
  app.pick(undefined, find("photo"), visible());
  assert.equal(app.isGuarded, false);
});

async function listen(t: TestContext, answer: (request: IncomingMessage, body: Buffer, response: ServerResponse) => void) {
  const http = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    answer(request, Buffer.concat(chunks), response);
  });
  await new Promise<void>((resolve) => http.listen(0, "127.0.0.1", resolve));
  t.after(() => {
    http.close();
    http.closeAllConnections();
  });
  return new URL(`http://127.0.0.1:${(http.address() as AddressInfo).port}/`);
}

test("the transport sends files, and tells how far it is", async (t) => {
  let got = "";
  const url = await listen(t, (request, body, response) => {
    if (request.method === "OPTIONS") response.writeHead(204, { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*" }).end();
    else {
      got = `${request.headers["content-type"]} ${body.length > 500_000} ${body.includes('filename="a.png"')}`;
      response.writeHead(201, { "Access-Control-Allow-Origin": "*", "Access-Control-Expose-Headers": "X-A", "X-A": "b: c" }).end("ok");
    }
  });
  const body = new FormData();
  body.append("photo", file(500_000));
  const progress: number[] = [];
  const response = await fetchTransport({ method: "POST", url, headers: {}, body, onProgress: (part) => progress.push(part) });
  assert.match(got, /^multipart\/form-data; ?boundary=\S+ true true$/);
  assert.deepEqual([response.status, response.body, response.headers.get("x-a")], [201, "ok", "b: c"]);
  assert.equal(progress.at(-1), 1);
  const nowhere = { method: "POST", url: new URL("http://127.0.0.1:1/"), headers: {}, body, onProgress: () => {} };
  await assert.rejects(fetchTransport(nowhere), /Could not send/);
});

test("the input shows the file and how far it is", async (t) => {
  const host = document.getElementById("app")!;
  server.on("GET /home", form()).on("POST /send", "", { status: 204 });
  let report = (_: number) => {};
  let finish = () => {};
  const slow = async (request: Request) => {
    if (request.onProgress) {
      report = request.onProgress;
      await new Promise<void>((resolve) => (finish = resolve));
    }
    return server.send(request);
  };
  t.after(mount(host, { registry: new Registry(), transport: slow, isDebug: true }));
  await wait(20);
  const input = host.querySelector<HTMLInputElement>("input[type=file]")!;
  const bar = host.querySelector<HTMLElement>("[role=progressbar]")!;
  Object.defineProperty(input, "files", { value: [file()] });
  input.dispatchEvent(new Event("change"));
  await wait(5);
  assert.match(input.parentElement!.textContent!, /a\.png/);
  assert.equal(bar.hidden, true);
  [...host.querySelectorAll("button")].at(-1)!.click();
  await wait(5);
  report(0.5);
  await wait(5);
  assert.deepEqual([bar.hidden, bar.getAttribute("aria-valuenow")], [false, "50"]);
  finish();
  await wait(5);
  assert.equal(bar.hidden, true);
});
