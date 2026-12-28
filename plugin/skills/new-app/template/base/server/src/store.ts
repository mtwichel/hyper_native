/** Everything the app knows. In memory, so it resets when the server restarts. */

export interface Item {
  id: number;
  title: string;
  notes: string;
}

export class Store {
  private items: Item[] = [];
  private nextId = 1;

  constructor() {
    this.add("Edit server/src/views.tsx", "Then pull to refresh. The app changes without a rebuild.");
  }

  all = () => this.items;
  find = (id: string) => this.items.find((item) => item.id === Number(id));

  add(title: string, notes: string) {
    const item = { id: this.nextId++, title, notes };
    this.items.unshift(item);
    return item;
  }

  remove(id: string) {
    this.items = this.items.filter((item) => item.id !== Number(id));
  }
}
