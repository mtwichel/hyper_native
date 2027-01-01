import "./setup.ts";
import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { parseSignal } from "../src/core/signal.ts";
import { mount, Registry } from "../src/index.ts";
import { FakeServer } from "./fake-server.ts";

let server: FakeServer;
let stop = () => {};
const host = document.getElementById("app")!;
const done: unknown[] = [];

class FakeAudio {
  state = "suspended";
  destination = {};
  resume = async () => void (this.state = "running");
  close = async () => {};
  decodeAudioData = async () => "decoded";
}
const setGlobal = (name: string, value: unknown) => Object.defineProperty(globalThis, name, { value, configurable: true });

beforeEach(() => {
  done.length = 0;
  Object.defineProperty(navigator, "vibrate", { value: (pattern: number[]) => done.push(pattern.length), configurable: true });
  setGlobal("AudioContext", FakeAudio);
  setGlobal("AudioBufferSourceNode", class {
    connect() {}
    start = () => done.push("sound");
  });
  setGlobal("fetch", async (url: string) => {
    done.push(url);
    return { arrayBuffer: async () => new ArrayBuffer(0) };
  });
  server = new FakeServer()
    .on("GET /", '<app href="/home"/>')
    .on("GET /home", '<screen title="Home"><button post="/pay" label="Pay"/></screen>', { "hyper-haptic": "error" });
});
afterEach(() => stop());

async function pay(headers: Record<string, string>, times = 1) {
  server.on("POST /pay", "", { status: 204, ...headers });
  stop = mount(host, { registry: new Registry().sound("paid", "/paid.wav"), transport: server.send });
  await wait(20);
  for (let i = 0; i < times; i++) {
    [...host.querySelectorAll<HTMLElement>("button")].find((each) => each.textContent === "Pay")!.click();
    await wait(20);
  }
}

test("an answer asks for a haptic, a sound, both or neither", () => {
  assert.deepEqual(parseSignal(new Headers({ "Hyper-Haptic": "success", "Hyper-Sound": "paid" })), { haptic: "success", sound: "paid" });
  assert.deepEqual(parseSignal(new Headers({ "Hyper-Haptic": "earthquake", "Hyper-Sound": "paid" })), { haptic: undefined, sound: "paid" });
  assert.equal(parseSignal(new Headers({ "Hyper-Haptic": "earthquake" })), undefined);
  assert.equal(parseSignal(new Headers()), undefined);
});

test("the answer to a control does both, and one that loads a screen neither", async () => {
  await pay({ "hyper-haptic": "warning", "hyper-sound": "paid" }, 2);
  // The file is read once.
  assert.deepEqual(done, [3, "/paid.wav", "sound", 3, "sound"]);
});

test("a sound that this app lacks does nothing", async () => {
  await pay({ "hyper-sound": "other" });
  assert.deepEqual(done, []);
});

test("a browser without either does nothing", async () => {
  Object.defineProperty(navigator, "vibrate", { value: undefined, configurable: true });
  setGlobal("AudioContext", undefined);
  await pay({ "hyper-haptic": "success", "hyper-sound": "paid" });
  assert.deepEqual(done, []);
  assert.ok(server.requests.includes("POST /pay"));
  assert.equal(host.querySelector(".h-toast, [role=alertdialog]"), null);
});
