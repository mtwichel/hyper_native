import { page } from "./setup.ts";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { beforeEach, test } from "node:test";
import { HyperApp } from "../src/core/app.ts";
import { uploadFile, type Upload } from "../src/core/upload.ts";
import { Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

for (const name of ["XMLHttpRequest", "File"]) {
  Object.defineProperty(globalThis, name, { value: (page.window as any)[name], configurable: true, writable: true });
}

let server: FakeServer;
let app: HyperApp;
let uploads: Upload[];
let status = 200;
let during = async () => {};
beforeEach(() => {
  server = new FakeServer().on("GET /", '<app href="/home"/>').on("GET /home", form()).on("POST /uploads", answer).on("POST /send", "", { status: 204 });
  [uploads, status, during] = [[], 200, async () => {}];
});

const form = (field = "") => `<screen title="Home"><button id="cancel" close="sheet"/><form id="f" post="/send"><text-field id="note" name="note" value="hi"/>
<file-field id="photo" name="photo" upload="/uploads" ${field}/></form><button id="send" submit="f"/></screen>`;
const answer = `<upload url="https://storage.test/8f2?s=1" ref="photos/8f2"><header name="X-Kind" value="photo"/>
<header name="authorization" value="Bearer secret"/><header name="Cookie" value="a=1"/></upload>`;

async function start(home = "https://shop.test/") {
  app = new HyperApp({
    home: new URL(home), transport: server.send, inputs: new Registry().inputs, catalogs: [], token: () => "secret",
    uploader: async (upload) => {
      uploads.push(upload);
      upload.onProgress(0.5);
      assert.equal(visible().progress.get(find("photo").uid), 0.5);
      await during();
      return status;
    },
  });
  await app.start();
}
const visible = () => app.visibleScreen!;
const find = (id: string) => visible().content!.first((element) => element.id === id)!;
const send = () => app.tap(find("send"), visible());
const pick = () => app.pick(new File(["abc"], "a.png", { type: "image/png" }), find("photo"), visible());
const asked = "POST /uploads name=a.png&type=image%2Fpng&size=3";
const sent = "POST /send note=hi&photo=photos%2F8f2";
const failure = "The file could not be uploaded. Please try again.";

test("a file goes to the storage service, and the form gets its name there", async () => {
  await start();
  pick();
  await send();
  assert.deepEqual(server.requests.slice(2), [asked, sent]);
  assert.equal(server.tokens.at(-1), "Bearer secret");
  assert.equal(uploads[0].url.href, "https://storage.test/8f2?s=1");
  assert.equal(uploads[0].file.size, 3);
});

test("the storage service never gets a cookie or a token", async () => {
  await start();
  pick();
  await send();
  assert.deepEqual(uploads[0].headers, { "X-Kind": "photo", "Content-Type": "image/png" });
});

test("a failed upload keeps the form, and can be tried again", async () => {
  await start();
  pick();
  status = 403;
  await send();
  assert.equal(visible().errorMessage, failure);
  assert.equal(server.requests.at(-1), asked);
  assert.equal(app.value(find("photo"), visible()), "a.png");
  assert.equal(visible().progress.size, 0);
  status = 200;
  server.on("POST /send", form('error="Blurred"'), { status: 422 });
  await send();
  assert.equal(uploads.length, 2);
  // The file has arrived, whatever is wrong with the form.
  server.on("POST /send", "", { status: 204 });
  await send();
  assert.deepEqual([uploads.length, server.requests.at(-1)], [2, sent]);
  // Once it is saved, the name may no longer be good.
  await send();
  assert.equal(uploads.length, 3);
});

test("the server can refuse an upload, with the form", async () => {
  server.on("POST /uploads", form('error="Too many"'), { status: 422 });
  await start();
  pick();
  await send();
  assert.equal(find("photo").get("error"), "Too many");
  assert.equal(visible().files.size, 1);
  assert.deepEqual([uploads.length, server.requests.at(-1)], [0, asked]);
});

test("an upload that is not secure is refused", async () => {
  server.on("POST /uploads", '<upload url="http://storage.test/8f2" ref="8f2"/>');
  await start();
  pick();
  await send();
  assert.deepEqual([uploads.length, visible().errorMessage], [0, failure]);
});

test("nothing is sent if the screen closes during the upload, or for no file", async () => {
  server.on("GET /edit", form());
  server.on("GET /home", '<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>');
  await start();
  await app.tap(find("edit"), visible());
  await send();
  assert.equal(server.requests.at(-1), "POST /send note=hi");
  pick();
  during = () => app.tap(find("cancel"), visible());
  await send();
  assert.equal(server.requests.at(-1), asked);
});

test("the request itself has the file, and no cookies", async (t) => {
  let got: unknown[] = [];
  const http = createServer(async (request, response) => {
    let body = "";
    for await (const chunk of request) body += chunk;
    if (request.method === "PUT") got = [request.url, body, request.headers["x-kind"], request.headers.cookie, request.headers.authorization,
      Object.keys(request.headers).filter((name) => name.startsWith("hyper-")).length];
    response.writeHead(request.method === "PUT" ? 201 : 204, {
      "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*", "Access-Control-Allow-Methods": "PUT",
    }).end();
  });
  await new Promise<void>((resolve) => http.listen(0, "127.0.0.1", resolve));
  t.after(() => {
    http.close();
    http.closeAllConnections();
  });
  const url = new URL(`http://127.0.0.1:${(http.address() as AddressInfo).port}/8f2?s=1`);
  page.cookieJar.setCookieSync("session=1", url.href);
  const file = new File(["abc"], "a.png", { type: "image/png" });
  assert.equal(await uploadFile({ url, headers: { "X-Kind": "photo" }, file, onProgress: () => {} }), 201);
  assert.deepEqual(got, ["/8f2?s=1", "abc", "photo", undefined, undefined, 0]);
});
