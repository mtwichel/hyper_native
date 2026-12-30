import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { HyperServer } from "hyper-native";
import { web } from "hyper-native/web";

test("fonts, images and types of the app's own are served, also to HEAD", async (t) => {
  const folder = mkdtempSync(join(tmpdir(), "hyper-web-"));
  const types = {
    ttf: "font/ttf", otf: "font/otf", woff: "font/woff", woff2: "font/woff2",
    gif: "image/gif", avif: "image/avif", jpeg: "image/jpeg", mp3: "audio/mpeg",
  };
  for (const extension of [...Object.keys(types), "xyz"]) writeFileSync(join(folder, `a.${extension}`), "12345");
  const app = new HyperServer().use(web({ folder, types: { ".mp3": "audio/mpeg" } }));
  const server = await app.listen(0);
  t.after(() => server.close());
  const send = (method: string, file: string) =>
    fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}/_web/${file}`, { method });

  for (const [extension, type] of Object.entries(types)) {
    const got = await send("GET", `a.${extension}`);
    assert.equal(got.headers.get("content-type"), type);
    assert.equal(await got.text(), "12345");
    const head = await send("HEAD", `a.${extension}`);
    assert.equal(head.status, 200);
    for (const name of ["content-type", "cache-control", "vary"]) assert.equal(head.headers.get(name), got.headers.get(name));
    assert.equal(head.headers.get("content-length"), "5");
    assert.equal(await head.text(), "");
  }
  for (const method of ["GET", "HEAD"]) {
    for (const file of ["a.xyz", "none.ttf"]) assert.equal((await send(method, file)).status, 404);
  }
});
