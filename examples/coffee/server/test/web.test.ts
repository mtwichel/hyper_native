import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { web } from "hyper-native/web";
import { coffeeApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

let origin = "";
let close = () => {};
before(async () => {
  const outside = mkdtempSync(join(tmpdir(), "hyper-web-"));
  const folder = join(outside, "dist");
  mkdirSync(folder);
  writeFileSync(join(outside, "secret.js"), "secret");
  writeFileSync(join(folder, "index.html"), "<!doctype html>page");
  writeFileSync(join(folder, "main.js"), "code");
  writeFileSync(join(folder, "icon.png"), Buffer.from([0x89, 0xff, 0x00]));
  writeFileSync(join(folder, ".env"), "secret");
  const server = await coffeeApp(new Store()).use(web({ folder })).listen(0);
  origin = `http://localhost:${(server.address() as AddressInfo).port}`;
  close = () => server.close();
});
after(() => close());

const get = (path: string, headers = {}) => fetch(origin + path, { headers });

test("one address gives a browser the page, and the client a screen", async () => {
  const page = await get("/menu", { Accept: "text/html,*/*" });
  assert.equal(await page.text(), "<!doctype html>page");
  assert.equal(page.headers.get("vary"), "Accept");
  const screen = await get("/menu", { Accept: "application/vnd.hyper+xml", "Hyper-Request": "screen" });
  assert.match(await screen.text(), /^<screen/);
  assert.equal(screen.headers.get("vary"), "Accept");
});

test("files are sent as they are, and nothing outside the folder is", async () => {
  const code = await get("/_web/main.js");
  assert.equal(code.headers.get("content-type"), "text/javascript; charset=utf-8");
  assert.deepEqual([...new Uint8Array(await (await get("/_web/icon.png")).arrayBuffer())], [0x89, 0xff, 0x00]);
  for (const path of ["/_web/..%2fsecret.js", "/_web/%2e%2e%2fsecret.js", "/_web/.env", "/_web/", "/_web/%zz", "/_web/none.js"]) {
    assert.equal((await get(path)).status, 404, path);
  }
});
