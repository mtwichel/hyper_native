import "hyper-native/map";
import assert from "node:assert/strict";
import { test } from "node:test";

test("a map has pins that are controls", () => {
  const map = (
    <map id="shops" label="Shops near you">
      <pin id="soho" latitude={51.51} longitude={-0.13} title="Soho" selected get="/shops/soho" open="sheet" />
      <pin latitude={51.45} longitude={0} title="Putney" selected={false} />
      <fallback><text>4 shops nearby</text></fallback>
    </map>
  );
  assert.equal(
    map.xml,
    '<map id="shops" label="Shops near you">'
      + '<pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" selected="true" get="/shops/soho" open="sheet"/>'
      + '<pin latitude="51.45" longitude="0" title="Putney"/>'
      + "<fallback><text>4 shops nearby</text></fallback></map>",
  );
  // @ts-expect-error A pin needs a place.
  void <pin title="Nowhere" />;
});
