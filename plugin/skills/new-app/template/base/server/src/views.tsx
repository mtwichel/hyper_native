import type { Item } from "./store.ts";

export const Shell = () => (
  <app>
    <tab id="items" title="Items" icon="home" href="/items" />
    <tab id="about" title="About" icon="info" href="/about" />
  </app>
);

export const NotFound = () => (
  <screen title="Not found">
    <empty title="That's gone" message="It may have been removed." icon="question">
      <button label="Back to the start" close="root" />
    </empty>
  </screen>
);

export const ItemsScreen = ({ items }: { items: Item[] }) => (
  <screen title="Items" title-display="large">
    <toolbar>
      <button placement="primary" icon="add" label="New item" get="/items/new" open="sheet" />
    </toolbar>
    {items.length === 0 ? (
      <empty title="No items yet" message="Add one with the plus button." icon="edit" />
    ) : (
      <list>
        {items.map((item) => (
          <item id={`item-${item.id}`} title={item.title} subtitle={item.notes || undefined} get={`/items/${item.id}`} open="push" loading-title={item.title}>
            <swipe-actions>
              <button label="Delete" icon="trash" role="destructive" delete={`/items/${item.id}`} />
            </swipe-actions>
          </item>
        ))}
      </list>
    )}
  </screen>
);

export const ItemScreen = ({ item }: { item: Item }) => (
  <screen title={item.title}>
    <toolbar>
      <button
        placement="secondary" label="Delete" icon="trash" role="destructive"
        delete={`/items/${item.id}?close`} confirm="Delete this item?"
      />
    </toolbar>
    <list>
      <text>{item.notes || "No notes."}</text>
    </list>
  </screen>
);

export const NewItemScreen = ({ title = "", notes = "", error }: { title?: string; notes?: string; error?: string }) => (
  <screen title="New item">
    <toolbar>
      <button placement="cancel" label="Cancel" close="sheet" />
      <button placement="confirm" label="Add" submit="new-item" />
    </toolbar>
    <form id="new-item" post="/items">
      <list>
        <text-field name="title" label="Title" value={title} error={error} />
        <text-field name="notes" label="Notes" value={notes} />
      </list>
    </form>
  </screen>
);

export const AboutScreen = () => (
  <screen title="About" title-display="large">
    <list>
      <text>Every screen in this app comes from its server, and is drawn with native components.</text>
    </list>
  </screen>
);
