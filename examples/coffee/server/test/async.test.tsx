import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { type Child, HyperServer, type Markup } from "hyper-native";

const wait = (time: number) => new Promise((resolve) => setTimeout(resolve, time));

async function Slow({ name, time = 0, children }: { name: string; time?: number; children?: Child }) {
  await wait(time);
  return <text id={name}>{children ?? `${name} & co`}</text>;
}
const Trip = async ({ names }: { names: string[] }) => {
  await wait(1);
  return <column>{names.map((name) => <Slow name={name} />)}</column>;
};
const Broken = async (): Promise<Markup> => { throw new Error("no trips"); };
const Empty = async () => <></>;

test("an async component works anywhere, and siblings keep their order", async () => {
  const markup = (
    <screen title="Trips">
      <list>
        {["a", "b", "c"].map((name, i) => <Slow name={name} time={30 - i * 10} />)}
        <Trip names={["d", "e"]} />
      </list>
      <>
        <Slow name="f"><Slow name="g" />!</Slow>
        <divider />
      </>
      <row><Empty /></row>
    </screen>
  );
  const text = (name: string) => `<text id="${name}">${name} &amp; co</text>`;
  assert.equal(await markup.render(), '<screen title="Trips"><list>' + ["a", "b", "c"].map(text).join("")
    + `<column>${text("d")}${text("e")}</column></list><text id="f">${text("g")}!</text><divider/><row></row></screen>`);
  assert.throws(() => markup.xml, /await markup\.render/);
});

test("markup without async components is still there at once", () => {
  assert.equal((<list>{[1, null, <text>2</text>, ""]}</list>).xml, "<list>1<text>2</text></list>");
  assert.equal(`${<list>{""}</list>}`, "<list/>");
});

test("siblings load at the same time", async () => {
  let loading = 0;
  let most = 0;
  const Counted = async () => {
    most = Math.max(most, ++loading);
    await wait(5);
    loading--;
    return <divider />;
  };
  await (<list><Counted /><section><Counted /></section>{[1, 2].map(() => <Counted />)}</list>).render();
  assert.equal(most, 4);
});

test("an error in one is handled like an error in the handler", async (t) => {
  t.mock.method(console, "error", () => {});
  const unhandled = t.mock.fn();
  process.on("unhandledRejection", unhandled);
  t.after(() => process.off("unhandledRejection", unhandled));
  const app = new HyperServer({ onError: (error, { path }) => <screen title={`${(error as Error).message} ${path}`} /> });
  app.get("/", () => <Slow name="home" />);
  app.get("/broken", () => <screen><Broken /><Slow name="a" time={5} /><Broken /></screen>);
  app.get("/unused", async () => {
    const unused = <Broken />;
    await wait(5);
    if (unused) throw new Error("other");
    return unused;
  });
  const server = await app.listen(0);
  t.after(() => server.close());
  const get = async (path: string) => {
    const response = await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}${path}`);
    return [response.status, await response.text()];
  };
  assert.deepEqual(await get("/"), [200, '<text id="home">home &amp; co</text>']);
  assert.deepEqual(await get("/broken"), [500, '<screen title="no trips /broken"/>']);
  assert.deepEqual(await get("/unused"), [500, '<screen title="other /unused"/>']);
  await wait(10);
  assert.equal(unhandled.mock.callCount(), 0);
});

test("the types still refuse what is wrong", () => {
  // @ts-expect-error: the name is missing.
  void (() => <Slow />);
  // @ts-expect-error: there is no such tag.
  void (() => <nonsense />);
  // @ts-expect-error: this is not markup.
  void (() => { const Wrong = async () => 7; return <Wrong />; });
});
