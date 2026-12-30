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
      <row wrap><chip icon="check" tone="success">Paid</chip></row>
      <banner tone="danger" title="Late" message="By a day"><button label="Pay" post="/pay" /></banner>
      <empty title="None"><image src="/none.png" /><button label="Add" get="/new" /></empty>
    </card>
  );
  assert.match(markup.xml, /^<card get="\/trip" padding="12"><image src="\/map.png" shape="rounded" fit="contain" zoom="true"\/>/);
  assert.match(markup.xml, /<row wrap="true"><chip icon="check" tone="success">Paid<\/chip><\/row>/);
});
