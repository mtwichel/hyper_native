import { mount, Registry, type Request, type Response } from "../../web/src/index.ts";
import "../../web/src/style.css";
import "./preview.css";

interface Example {
  code: string;
  answers: Record<string, string>;
  isFixed: boolean;
}

const base = document.body.dataset.base!;
const example: Example = JSON.parse(window.name || '{"code":"<text>Nothing to preview</text>","answers":{}}');

// Every preview has the same address, so one would begin with the colors of another.
localStorage.removeItem(`hyper theme ${new URL(`${base}/preview/`, location.href)}`);
keepHistory();
followTheme();
// A form with changes would keep the reader from leaving the documentation.
addEventListener("beforeunload", (event) => event.stopImmediatePropagation(), { capture: true });

const { code } = example;
const isApp = code.startsWith("<app");
const isScreen = code.startsWith("<screen");
document.body.classList.toggle("only-content", !isApp && !isScreen);
const screen = isScreen ? code
  : /^<(list|grid|form|empty|slot)\b/.test(code) ? `<screen>${code}</screen>`
  : `<screen><column padding="16" spacing="12">${code}</column></screen>`;

mount(document.body, { registry: new Registry().image("lake", `${base}/samples/lake.svg`), url: `${base}/preview/`, transport: answer });
if (!example.isFixed) fit();

/** Stands in for a server. */
async function answer({ method, url, body }: Request): Promise<Response> {
  await new Promise((resolve) => setTimeout(resolve, method === "GET" ? 0 : 300));
  const path = url.pathname;
  const reply = (body: string, message?: string): Response => ({
    status: body ? 200 : 204, url, body: body.replace(/ (src|poster)="\//g, ` $1="${base}/samples/`),
    headers: new Headers({ "Content-Type": "application/vnd.hyper+xml", ...(message && { "Nav-Message": encodeURIComponent(message) }) }),
  });
  if (path === `${base}/preview/`) return reply(isApp ? code : '<app href="/example"/>');
  if (path === "/example") return reply(screen);
  const known = example.answers[`${method} ${path}`];
  if (known !== undefined) return reply(known);
  if (method === "GET") {
    return reply(`<screen title="${escape(path)}"><column padding="16"><text tone="secondary">Your server decides what is here.</text></column></screen>`);
  }
  const values = [...(typeof body === "string" ? new URLSearchParams(body) : (body ?? []))]
    .map(([name, value]) => `${name}=${typeof value === "string" ? value : value.name}`);
  return reply("", [`${method} ${path}`, ...values].join("  "));
}

function escape(text: string) {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;");
}

/** Keeps the history of a frame out of the reader's, whose back button should leave the page. */
function keepHistory() {
  const states: unknown[] = [null];
  let index = 0;
  Object.defineProperty(history, "state", { get: () => states[index] });
  history.pushState = (state) => void states.splice(++index, Infinity, state);
  history.replaceState = (state) => void (states[index] = state);
  history.go = (steps = 0) => {
    index = Math.max(0, Math.min(states.length - 1, index + steps));
    setTimeout(() => dispatchEvent(new PopStateEvent("popstate")));
  };
}

/** Light or dark, as the page around it. */
function followTheme() {
  const page = parent.document.documentElement;
  const update = () => (document.documentElement.style.colorScheme = page.dataset.theme ?? "light dark");
  update();
  new MutationObserver(update).observe(page, { attributeFilter: ["data-theme"] });
}

/** Makes the frame as high as its content, once that is there. */
function fit() {
  const frame = window.frameElement as HTMLIFrameElement;
  let width = 0;
  const measure = () => {
    const scroller = document.querySelector(".h-scroller");
    if (!scroller || innerWidth === width) return;
    width = innerWidth;
    frame.style.height = "0";
    const height = [...document.querySelectorAll<HTMLElement>(".h-bar, .h-bottom, .h-tabs")].reduce((sum, bar) => sum + bar.offsetHeight, scroller.scrollHeight);
    frame.style.height = `${height + 2}px`;
  };
  const observer = new MutationObserver(() => {
    if (!document.querySelector(".h-body")?.childElementCount) return;
    observer.disconnect();
    measure();
    addEventListener("resize", measure);
  });
  observer.observe(document.body, { childList: true, subtree: true });
}
