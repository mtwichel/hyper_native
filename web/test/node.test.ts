import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { h, mount, Node, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

// What a component can do. NodeTest.kt, NodeTests.swift and node_test.dart have the same.

let stop = () => {};
afterEach(() => stop());

async function open(xml: string) {
  const server = new FakeServer();
  server.on("GET /", '<app href="/menu/latte"/>');
  server.on("GET /menu/latte", `<screen title="Latte">${xml}</screen>`);
  const nodes: Record<string, Node> = {};
  const own = (node: Node) => {
    nodes[node.string("name") ?? ""] = node;
    return h("div");
  };
  history.replaceState(null, "", "/");
  const registry = new Registry().icon("cup", "M0,0h24v24z").icon("play", "M0,0h9v9z").component("own", own).input("find", own);
  stop = mount(document.getElementById("app")!, { registry, transport: server.send });
  await wait(20);
  return { server, nodes };
}

test("an address starts from its screen", async () => {
  const { nodes } = await open('<own a="a.png" b="/a.png?b=1" c="https://cdn.test/a.png" d="javascript:alert(1)" e="file:///etc/hosts" f="http://["/>');
  const url = (name: string) => nodes[""]!.url(name)?.href;
  assert.equal(url("a"), new URL("/menu/a.png", location.href).href);
  assert.equal(url("b"), new URL("/a.png?b=1", location.href).href);
  assert.equal(url("c"), "https://cdn.test/a.png");
  for (const name of ["d", "e", "f", "missing"]) assert.equal(url(name), undefined);
});

test("icons come from the registry", async () => {
  const { nodes } = await open('<own icon="cup" other="nope"/>');
  const node = nodes[""]!;
  const path = (icon?: SVGElement) => icon?.querySelector("path")?.getAttribute("d");
  assert.equal(path(node.icon("icon")), "M0,0h24v24z");
  assert.equal(path(node.iconNamed("cup")), "M0,0h24v24z");
  assert.equal(path(node.icon("other")), path(node.iconNamed("question")));
  assert.equal(node.icon("missing"), undefined);
  assert.equal(path(node.iconNamed("play")), "M0,0h9v9z", "an icon of the app wins");
});

test("only a row of a list itself is a row", async () => {
  const { nodes } = await open('<own name="outside"/><list><own name="loose"/><section><own name="in section"/><row><own name="in row"/></row></section></list>');
  assert.deepEqual(Object.fromEntries(Object.entries(nodes).map(([name, node]) => [name, node.isRow])),
    { outside: false, loose: true, "in section": true, "in row": false });
});

test("an input can wait while the user types", async () => {
  const { server, nodes } = await open('<find name="q" get="/results" target="#none"/>');
  server.requests.length = 0;
  const node = nodes["q"]!;
  node.enter("l", Node.typingDelay);
  node.enter("la", Node.typingDelay);
  await wait(100);
  assert.deepEqual(server.requests, []);
  await wait(400);
  assert.deepEqual(server.requests, ["GET /results?q=la"]);
});
