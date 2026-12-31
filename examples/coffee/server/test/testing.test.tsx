import assert from "node:assert/strict";
import { test } from "node:test";
import { HyperServer, Markup, reply } from "hyper-native";
import { TestClient } from "hyper-native/testing";
import { coffeeApp } from "../src/app.tsx";
import { Store } from "../src/store.ts";

/** An app whose first screen has this in it. */
function shop(home: () => Markup, options: ConstructorParameters<typeof HyperServer>[0] = {}) {
  const app = new HyperServer({ log: false, ...options });
  app.get("/", () => <app href="/home" />);
  app.get("/home", () => <screen title="Home">{home()}</screen>);
  return app;
}
async function open(app: HyperServer<any>, options?: ConstructorParameters<typeof TestClient>[1]) {
  const user = new TestClient(app, options);
  await user.open();
  return user;
}

test("someone orders a coffee", async (t) => {
  t.mock.method(console, "log", () => {});
  const store = new Store(() => 0, 1000);
  const user = await open(coffeeApp(store), { inputs: { "cup-size": "m" } });
  assert.deepEqual(user.places, ["/menu"]);

  await user.fill({ tag: "search" }, "latte");
  const drink = user.find({ tag: "drink-card", name: "Latte" });
  await user.tap(drink);
  await user.tap({ get: "/menu/latte/customise" });
  assert.deepEqual(user.places, ["/menu", "/menu/latte", "sheet /menu/latte/customise"]);
  await user.submit();
  assert.equal(user.status, 422);
  await user.fill({ name: "milk" }, "oat");
  await user.fill({ name: "size" }, "l");
  await user.fill({ name: "name" }, "Zoë");
  await user.submit();
  assert.deepEqual(user.places, ["/menu", "/menu/latte"]);
  assert.deepEqual(store.bag.map(({ size, milk, name }) => [size, milk, name]), [["l", "oat", "Zoë"]]);

  // The badge is right on this screen, and on the one below.
  assert.equal(user.find({ get: "/bag" }).get("badge"), "1");
  await user.back();
  assert.equal(user.find({ get: "/bag" }).get("badge"), "1");

  await user.tap({ get: "/bag" });
  await user.tap({ post: "/orders" });
  if (user.question) await user.confirm();
  assert.equal(user.tab, "orders");
  assert.deepEqual(user.places, ["/orders", `/orders/${store.orders[0].id}`]);
  assert.equal(user.find("#tab-orders").get("badge"), "1");
});

test("elements are found by id, label, tag or any attribute", async () => {
  const user = await open(shop(() => (
    <>
      <list id="people">
        <item id="zoe" title="Zoë"><swipe-actions><button label="Remove" delete="/zoe" /></swipe-actions></item>
        <item id="ada" title="Ada"><swipe-actions><button label="Remove" delete="/ada" /></swipe-actions></item>
      </list>
      <row><chip>Paid</chip></row>
      <text>By <b>going</b> on you accept &amp; <link get="/terms">Terms</link>.</text>
      <text>going</text>
      <fallback><text>Old</text></fallback>
    </>
  )));
  assert.equal(user.find("#zoe").get("title"), "Zoë");
  assert.equal(user.find("Paid").tag, "chip");
  assert.equal(user.find("going").tag, "text");
  assert.equal(user.find("Terms").tag, "link");
  assert.equal(user.find("By going on you accept & Terms.").children.length, 2);
  assert.equal(user.findAll({ tag: "item" }).length, 2);
  assert.equal(user.find("#ada").find("Remove").get("delete"), "/ada");
  assert.equal(user.find({ tag: "button", delete: "/zoe" }).get("label"), "Remove");
  assert.deepEqual([user.has("Old"), user.has("Zoë")], [false, true]);
  assert.throws(() => user.find("Remove"), /2 elements in <screen "Home"> fit "Remove"/);
  assert.throws(() => user.find("Eve"), /Nothing in <screen "Home"> fits "Eve"\. It has <list #people>, <item #zoe>/);
  await assert.rejects(user.tap("Zoë"), /<item #zoe> is not something that can be tapped/);
  await assert.rejects(new TestClient(shop(() => <text />)).tap("x"), /Call `open\(\)` first/);
});

test("a form sends the values that are in it", async () => {
  const sent: string[][] = [];
  const app = shop(() => (
    <>
      <form id="f" post="/save">
        <hidden name="version" value={7} />
        <text-field name="title" label="Title" value="Tea" />
        <text-area name="notes" label="Notes" />
        <toggle name="hot" label="Hot" />
        <picker name="size" label="Size"><option value="s" label="Small" /><option value="m" label="Medium" /></picker>
        <multi-picker name="extra" label="Extras" marker="extra-sent"><option value="oat" label="Oat" /><option value="soy" label="Soy" /></multi-picker>
        <stepper name="count" label="Count" min={2} />
        {new Markup('<stars name="stars"/>')}
        <button label="Price" submit post="/price" />
      </form>
      <text-field name="outside" label="Outside" />
      <button label="Save" submit="f" />
      <button label="Later" submit="f" disabled />
    </>
  ));
  const answer = ({ form, path }: { form: URLSearchParams; path: string }) => {
    sent.push([path, ...[...form].map((pair) => pair.join("="))]);
    return reply(undefined);
  };
  app.post("/save", answer);
  app.post("/price", answer);
  const user = await open(app, { inputs: { stars: "3" } });
  await user.tap("Save");
  await user.fill("Title", "Milk & é");
  await user.fill("Notes", "a\nb");
  await user.fill("Hot", true);
  await user.fill("Size", "Medium");
  await user.fill("Extras", ["soy", "Oat"]);
  await user.fill("Count", 4);
  await user.fill("stars", 5);
  assert.deepEqual([user.value("Extras"), user.value("Size")], ["soy\noat", "m"]);
  await user.tap("Price");
  assert.deepEqual(sent, [
    ["/save", "version=7", "title=Tea", "notes=", "hot=false", "size=s", "extra-sent=true", "count=2", "stars=3"],
    ["/price", "version=7", "title=Milk & é", "notes=a\nb", "hot=true", "size=m", "extra-sent=true", "extra=soy", "extra=oat", "count=4", "stars=5"],
  ]);
  await assert.rejects(user.fill("Size", "Huge"), /has no option "Huge"\. It has Small, Medium/);
  await assert.rejects(user.fill("version", "8"), /hidden/);
  await assert.rejects(user.fill("Save", "x"), /is not something that takes a value/);
  await assert.rejects(user.tap("Later"), /is disabled/);
});

test("what is disabled can't be used, and its value is not sent", async () => {
  const sent: string[][] = [];
  const app = shop(() => (
    <column>
      <form id="order" post="/save">
        <text-field name="a" label="A" value="1" />
        <text-field name="b" label="B" value="2" disabled />
        <picker name="size" label="Size">
          <option value="s" label="Small" disabled />
          <option value="m" label="Medium" />
        </picker>
        <button label="Save" submit="" />
      </form>
      <form id="off" post="/save" disabled><text-field name="c" value="3" /></form>
      <button label="Send" submit="off" />
      <button label="Live" get="/live" trigger="every 5s" target="this" disabled />
    </column>
  ));
  app.post("/save", ({ form }) => {
    sent.push([...form].map(([name, value]) => `${name}=${value}`));
    return reply(undefined);
  });
  const user = await open(app);
  await user.tap("Save");
  assert.deepEqual(sent, [["a=1", "size=m"]]);
  await assert.rejects(user.fill("B", "x"), /is disabled/);
  await assert.rejects(user.fill("Size", "Small"), /is disabled/);
  await assert.rejects(user.tap("Send"), /is disabled/);
  await assert.rejects(user.submit("#off"), /is disabled/);
  await assert.rejects(user.run("Live"), /is disabled/);
  assert.equal(sent.length, 1);
});

test("files go with their form, and stay after a mistake", async () => {
  const got: string[] = [];
  const form = (error?: string) => (
    <form id="f" post="/photos">
      <file-field name="photo" label="Photo" error={error} max-size={10} />
      <file-field name="film" label="Film" upload="/uploads" />
      <button label="Send" submit />
    </form>
  );
  const app = shop(form);
  app.post("/uploads", ({ form }) => <upload url="https://storage.test/1" ref={`ref-${form.get("name")}`} />);
  app.post("/photos", ({ files, form: values }) => {
    got.push(`${files.map(({ name, content }) => `${name} ${content}`)} ${values.get("film")}`);
    return got.length === 1 ? reply(<screen>{form("Again")}</screen>, { status: 422 }) : reply(undefined);
  });
  const user = await open(app);
  await user.fill("Photo", new File(["abc"], "a.png"));
  await user.fill("Film", new File(["long"], "b.mov"));
  await assert.rejects(user.fill("Photo", new File(["more than ten"], "c.png")), /at most 10 bytes/);
  await user.tap("Send");
  assert.deepEqual([user.find("Photo").get("error"), user.value("Photo")], ["Again", "a.png"]);
  await user.tap("Send");
  assert.deepEqual(got, ["a.png abc ref-b.mov", "a.png abc ref-b.mov"]);
});

test("each client has its own cookies", async () => {
  const app = new HyperServer<string>({
    log: false, auth: { user: ({ cookies }) => cookies.session, signedOut: () => <app href="/sign-in" /> },
  });
  app.get("/", () => <app><tab id="me" title="Me" icon="person" href="/me" /></app>);
  app.get("/me", ({ user }) => <screen title={user}><button label="Sign out" post="/sign-out" /></screen>);
  app.get("/orders/7", () => <screen title="Order 7" />);
  app.public.get("/sign-in", () => (
    <screen title="Sign in"><form post="/sign-in"><text-field name="name" label="Name" /><button label="Go" submit /></form></screen>
  ));
  app.public.post("/sign-in", ({ form }) =>
    reply(<app><tab id="me" title="Me" icon="person" href="/me" /></app>, { cookies: { session: { value: form.get("name")!, maxAge: 60 } } }));
  app.post("/sign-out", () => reply(<app href="/sign-in" />, { cookies: { session: null } }));

  const [zoe, ada] = [await open(app), await open(app)];
  for (const [user, name] of [[zoe, "Zoë"], [ada, "Ada"]] as const) {
    assert.deepEqual([user.status, user.places], [200, ["/sign-in"]]);
    await user.fill("Name", name);
    await user.tap("Go");
  }
  assert.deepEqual([zoe.screen.get("title"), ada.screen.get("title")], ["Zoë", "Ada"]);
  await zoe.open();
  assert.equal(zoe.screen.get("title"), "Zoë");
  await zoe.tap("Sign out");
  assert.deepEqual([zoe.cookies, ada.cookies], [{}, { session: "Ada" }]);

  // A link waits until they have signed in.
  await zoe.open("/orders/7");
  assert.deepEqual(zoe.places, ["/sign-in"]);
  await zoe.fill("Name", "Zoë");
  await zoe.submit();
  assert.deepEqual([zoe.tab, zoe.places], ["me", ["/me", "/orders/7"]]);
  assert.equal((await open(app, { cookies: { session: "Eve" } })).screen.get("title"), "Eve");
});

test("an answer goes to its target, and updates go everywhere", async () => {
  const app = new HyperServer({ log: false });
  app.get("/", () => <app><tab id="a" title="A" icon="home" href="/a" /><tab id="b" title="B" icon="home" href="/b" /></app>);
  app.get("/a", () => (
    <screen title="A">
      <text id="count">0</text>
      <list id="list"><item id="one" title="One" get="/a/one" /></list>
      <button label="More" get="/more" target="#list" swap="append" />
      <button id="self" label="Flip" post="/flip" target="this" />
      <button label="Empty" get="/empty" target="#list" swap="inner" />
    </screen>
  ));
  app.get("/b", () => <screen title="B"><text id="count">0</text></screen>);
  app.get("/a/one", () => (
    <screen title="One"><button label="Count" post="/count" /><button label="Lost" post="/count" target="#gone" /><button label="Broken" post="/broken" /></screen>
  ));
  app.get("/more", () => <><item title="Two" /></>);
  app.post("/flip", () => <response><button id="self" label="Flop" post="/flip" target="this" /></response>);
  app.get("/empty", () => <response />);
  app.post("/count", () => (
    <response>
      <text>New</text>
      <response><update target="#count"><text id="count">1</text></update></response>
      <update target="#tab-b" badge={3} title="" />
      <update target="#nowhere" swap="delete" />
    </response>
  ));
  const user = await open(app);
  await user.tap("B");
  await user.tap("A");
  await user.tap("More");
  assert.deepEqual(user.find("#list").children.map((each) => each.get("title")), ["One", "Two"]);
  await user.tap("Flip");
  assert.ok(user.has("Flop"));
  await user.tap("One");
  await user.tap("Count");
  assert.deepEqual([user.find("#tab-b").get("badge"), user.find("#tab-b").get("title")], ["3", undefined]);
  await assert.rejects(user.tap("Lost"), /POST \/count answered 200 for the target "#gone" of <button "Lost">, which is not on \/a\/one/);
  await assert.rejects(user.tap("Broken"), /POST \/broken answered 404, with no markup/);
  await user.back();
  assert.equal(user.find("#count").text, "1");
  await user.tap("Empty");
  assert.equal(user.find("#list").children.length, 0);
  await user.tap("#tab-b");
  assert.equal(user.find("#count").text, "1");
});

test("the server can close, switch, open and say something", async () => {
  const app = new HyperServer({ log: false, notFound: () => <screen title="Gone" /> });
  let count = 0;
  app.get("/", () => <app start="/a/welcome"><tab id="a" title="A" icon="home" href="/a" /><tab id="b" title="B" icon="home" href="/b" /></app>);
  app.get("/a", () => reply(<screen title={`A ${++count}`}><button label="New" get="/new" open="sheet" /></screen>, { groups: ["a"] }));
  app.get("/b", () => <screen title="B" />);
  app.get("/b/7", () => <screen title="B 7"><button label="Web" get="mailto:a@b.test" open="browser" /><button label="Gone" get="/nope" /></screen>);
  app.get("/a/welcome", () => <screen title="Welcome"><button label="Close" close="screen" /></screen>);
  app.get("/new", () => <screen title="New"><button label="Next" get="/next" /></screen>);
  app.get("/next", () => <screen title="Next"><button label="Save" post="/save" confirm="Sure?" confirm-label="Yes" /></screen>);
  app.post("/save", () => reply(undefined, {
    close: "sheet", tab: "b", open: "push /b/7", invalidates: ["a"], message: { text: "Saved é", tone: "success" },
  }));
  const user = await open(app);
  assert.deepEqual(user.places, ["/a", "/a/welcome"]);
  await user.tap("Close");
  assert.equal(user.screen.get("title"), "A 1");
  await user.tap("New");
  await assert.rejects(user.tap("#tab-b"), /under a sheet/);
  await user.tap("Next");
  assert.deepEqual(user.places, ["/a", "sheet /new", "/next"]);
  await user.tap("Save");
  assert.deepEqual(user.question, { title: "Sure?", button: "Yes" });
  await assert.rejects(user.tap("Save"), /The app asks "Sure\?"/);
  user.cancel();
  assert.deepEqual(user.places, ["/a", "sheet /new", "/next"]);
  await user.tap("Save");
  await user.confirm();
  assert.deepEqual([user.tab, user.places, user.message], ["b", ["/b", "/b/7"], { text: "Saved é", tone: "success" }]);
  await user.tap("Web");
  assert.deepEqual([user.outside, user.message], [{ kind: "browser", value: "mailto:a@b.test" }, undefined]);
  await user.tap("Gone");
  assert.deepEqual([user.status, user.screen.get("title")], [404, "Gone"]);
  await user.tap("A");
  assert.equal(user.screen.get("title"), "A 2");
});

test("typing can ask the server, and leaving asks about what was typed", async () => {
  const app = shop(() => <button label="Edit" get="/edit" open="sheet" />);
  const edit = (error?: string) => (
    <screen title="Edit">
      <button label="Cancel" close="sheet" />
      <form id="f" post="/edit" guard="Discard changes?">
        <text-field name="city" label="City" get="/cities" target="this" swap="inner" error={error} />
        <text-field name="code" label="Code" kind="password" />
        <picker name="start" label="Start" get="/times" include="form" target="#end"><option value="1" label="1" /><option value="2" label="2" /></picker>
        <picker id="end" name="end" label="End"><option value="2" label="2" /></picker>
      </form>
    </screen>
  );
  app.get("/edit", () => edit());
  app.get("/cities", ({ query }) => <response><option value={`${query.get("city")}is`} label="Paris" /></response>);
  app.get("/times", ({ query }) => <picker id="end" name="end" label="End"><option value={`${query.get("start")}+${query.get("city")}`} label="Later" /></picker>);
  app.post("/edit", ({ form }) => (form.get("city") === "Paris" ? reply(undefined, { close: "sheet" }) : reply(edit("Where?"), { status: 422 })));
  const user = await open(app);
  await user.tap("Edit");
  await user.tap("Cancel");
  await user.tap("Edit");
  await user.fill("City", "Par");
  assert.ok(user.has({ tag: "option", value: "Paris" }));
  assert.equal(user.value("City"), "Par");
  await user.fill("Start", "2");
  assert.equal(user.value("End"), "2+Par");
  await user.tap("Cancel");
  assert.equal(user.question?.title, "Discard changes?");
  user.cancel();
  await user.submit();
  assert.equal(user.find("City").get("error"), "Where?");
  await user.fill("City", "Paris");
  await user.submit();
  assert.deepEqual([user.question, user.places], [undefined, ["/home"]]);
});

test("a control that runs by itself is run by the test", async () => {
  let step = 0;
  const app = shop(() => <column id="status" get="/status" trigger="every 5s" target="this"><text>0</text></column>);
  app.get("/status", () => <column id="status"><text>{++step}</text></column>);
  const user = await open(app);
  await assert.rejects(user.tap("#status"), /can be tapped/);
  await user.run("#status");
  assert.equal(user.find("#status").text, "1");
});

test("signing in on a page comes back with what the service gave", async () => {
  const app = shop(() => <button label="Connect" post="/connect" />);
  app.post("/connect", () => reply(undefined, { open: "auth /connected https://id.test/authorize?state=s1", cookies: { state: "s1" } }));
  app.get("/connected", ({ query, cookies }) => (query.get("code") === "1" && cookies.state === "s1" ? <app href="/done" /> : reply(undefined)));
  app.get("/done", () => <screen title="Connected" />);
  const user = await open(app);
  await assert.rejects(user.comeBack("code=1"), /No page/);
  await user.tap("Connect");
  assert.deepEqual(user.outside, { kind: "auth", value: "https://id.test/authorize?state=s1" });
  await assert.rejects(user.comeBack("code=1&state=other"), /refuses this `state`/);
  await user.tap("Connect");
  await user.comeBack("code=1&state=s1");
  assert.equal(user.screen.get("title"), "Connected");
});

test("what no client would show is an error", async () => {
  const app = shop(() => <><button label="Bad" get="/bad" /><button label="Text" get="/text" /><button label="Away" post="/away" /></>);
  app.use(async ({ url }, next) => {
    const xml = { "Content-Type": "application/vnd.hyper+xml" };
    if (url.pathname === "/bad") return { status: 200, headers: xml, body: "<screen><text>a & b</text></screen>" };
    if (url.pathname === "/away") return { status: 303, headers: { Location: "https://other.test/" } };
    if (url.pathname === "/old") return { status: 303, headers: { Location: "/new?a=1", "Set-Cookie": "b=2; Path=/" } };
    return next();
  });
  app.get("/text", () => <text>Hi</text>);
  app.get("/new", ({ cookies }) => <screen title={`New ${cookies.b}`} />);
  const user = await open(app);
  await assert.rejects(user.tap("Bad"), /not XML: an & stands alone, at/);
  await user.back();
  await assert.rejects(user.tap("Text"), /GET \/text answered 200 with <text>, not a <screen>/);
  await user.back();
  await assert.rejects(user.tap("Away"), /redirects to another server/);
  await user.open("/old");
  assert.deepEqual([user.screen.get("title"), user.places.at(-1)], ["New 2", "/new?a=1"]);
});
