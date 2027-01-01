import assert from "node:assert/strict";
import { test } from "node:test";

// Also checks the types of these tags.

test("markup in text keeps its spaces, and what users write can't become markup", () => {
  const name = '<link post="/delete">Ada</link>';
  const text = <text>Read <b>all</b> of <link get="/terms" open="sheet">the <i>terms</i></link>, {name}.</text>;
  assert.equal(
    text.xml,
    '<text>Read <b>all</b> of <link get="/terms" open="sheet">the <i>terms</i></link>, ' +
      "&lt;link post=&quot;/delete&quot;&gt;Ada&lt;/link&gt;.</text>",
  );
});

test("pictures, people, cards and notices", () => {
  const markup = (
    <card get="/trip" padding={12}>
      <image src="/map.png" shape="rounded" fit="contain" zoom />
      <avatar-stack max={2} size="small"><avatar name="Ada" src="/ada.jpg" /><avatar name="Bo" /></avatar-stack>
      <code-image kind="code-128" value="GIFT-1234" label="Gift card" />
      <image asset="logo" fallback-icon="photo" />
      <avatar name="Di" asset="di" fallback-asset="person" />
      <image src="/film.png" label="Film"><badge corner="top-leading">12:34</badge><progress value={0.4} /></image>
      <row wrap><chip icon="check" tone="success">Paid</chip></row>
      <banner tone="danger" title="Late" message="By a day"><button label="Pay" post="/pay" /></banner>
      <empty title="None"><image src="/none.png" /><button label="Add" get="/new" /></empty>
    </card>
  );
  assert.match(markup.xml, /^<card get="\/trip" padding="12"><image src="\/map.png" shape="rounded" fit="contain" zoom="true"\/>/);
  assert.match(markup.xml, /<code-image kind="code-128" value="GIFT-1234" label="Gift card"\/>/);
  assert.match(markup.xml, /<image asset="logo" fallback-icon="photo"\/>/);
  // @ts-expect-error
  <image label="Nothing to show" />;
  assert.match(markup.xml, /label="Film"><badge corner="top-leading">12:34<\/badge><progress value="0.4"\/><\/image>/);
  assert.match(markup.xml, /<row wrap="true"><chip icon="check" tone="success">Paid<\/chip><\/row>/);
});

test("a component can't have a prop named key, which JSX keeps for itself", () => {
  const Named = (props: { key: string; label: string }) => <text>{props.key ?? "nothing"} {props.label}</text>;
  const Maybe = async (props: { key?: number }) => <text>{props.key ?? "nothing"}</text>;
  const Fine = ({ label }: { label?: string } | { label: string; id: string }) => <text>{label}</text>;
  const Loose = (props: any) => <text>{props.label}</text>;
  // @ts-expect-error
  assert.equal((<Named key="a" label="b" />).xml, "<text>nothing b</text>");
  // @ts-expect-error
  <Maybe key={1} />;
  // @ts-expect-error
  <Maybe />;
  // @ts-expect-error
  <Fine key="a" label="b" />;
  assert.equal((<><Fine label="b" /><Fine label="b" id="c" /><Loose label="b" /></>).xml, "<text>b</text>".repeat(3));
});

test("a theme has colors for light and dark", () => {
  const markup = <theme><color name="accent" value="#7b4f2e" dark="#f0bd95" /><color name="row" value="#ffffff" /></theme>;
  assert.equal(markup.xml, '<theme><color name="accent" value="#7b4f2e" dark="#f0bd95"/><color name="row" value="#ffffff"/></theme>');
  assert.equal((<app href="/home" theme="/theme" />).xml, '<app href="/home" theme="/theme"/>');
});

test("an app has a place for something that stays", () => {
  assert.equal((<app href="/home"><accessory id="now" /></app>).xml, '<app href="/home"><accessory id="now"/></app>');
});
