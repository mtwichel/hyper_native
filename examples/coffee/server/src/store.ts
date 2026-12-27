/** The shop. One customer, in memory: it all resets when the server restarts. */

export interface Drink {
  id: string;
  name: string;
  note: string;
  about: string;
  kind: "Espresso" | "Filter" | "Not coffee";
  /** In cents, for a medium. */
  price: number;
  color: string;
  pairs: string[];
}

export const drinks: Drink[] = [
  { id: "latte", name: "Latte", note: "Smooth, mostly milk", about: "Two shots under a lot of steamed milk, with a thin layer of foam.", kind: "Espresso", price: 450, color: "C89F7A", pairs: ["cortado", "chai"] },
  { id: "cortado", name: "Cortado", note: "Equal parts", about: "Espresso cut with the same amount of warm milk. Small and strong.", kind: "Espresso", price: 400, color: "9C6B4A", pairs: ["espresso", "latte"] },
  { id: "espresso", name: "Espresso", note: "Short and bright", about: "A double shot of this month's single origin.", kind: "Espresso", price: 325, color: "4B2E20", pairs: ["cortado", "pour-over"] },
  { id: "pour-over", name: "Pour Over", note: "Takes four minutes", about: "Brewed by the cup, so you taste the bean and not the machine.", kind: "Filter", price: 525, color: "7A4A2B", pairs: ["cold-brew", "espresso"] },
  { id: "cold-brew", name: "Cold Brew", note: "Steeped overnight", about: "Eighteen hours in cold water. Low acid, served over ice.", kind: "Filter", price: 475, color: "3B2A22", pairs: ["pour-over", "matcha"] },
  { id: "matcha", name: "Matcha", note: "Whisked to order", about: "Ceremonial grade, with oat milk unless you say otherwise.", kind: "Not coffee", price: 550, color: "8DAA5B", pairs: ["chai", "latte"] },
  { id: "chai", name: "Chai", note: "Spiced in house", about: "Black tea, cardamom, ginger and clove, simmered every morning.", kind: "Not coffee", price: 475, color: "B9784A", pairs: ["matcha", "latte"] },
];

export const sizes = { s: { label: "Small", extra: -50 }, m: { label: "Medium", extra: 0 }, l: { label: "Large", extra: 75 } };
export const milks = { whole: "Whole", oat: "Oat", almond: "Almond", none: "None" };
export type Size = keyof typeof sizes;
export type Milk = keyof typeof milks;

export interface BagItem {
  id: number;
  drink: Drink;
  size: Size;
  milk: Milk;
  shots: number;
  name: string;
}

export interface Order {
  id: number;
  items: BagItem[];
  placedAt: number;
}

export const steps = ["Received", "Brewing", "Ready", "Collected"];

export class Store {
  bag: BagItem[] = [];
  orders: Order[] = [];
  favorites = new Set<string>(["cortado"]);
  settings = { offers: true, receipts: false };
  private nextId = 1;

  /** `now` and `stepMs` are replaced in tests. */
  constructor(readonly now = () => Date.now(), readonly stepMs = 6000) {}

  drink = (id: string) => drinks.find((drink) => drink.id === id);

  search(query: string) {
    const words = query.trim().toLowerCase();
    return drinks.filter((drink) => `${drink.name} ${drink.note} ${drink.kind}`.toLowerCase().includes(words));
  }

  add(item: Omit<BagItem, "id">) {
    this.bag.push({ ...item, id: this.nextId++ });
  }

  remove(id: number) {
    this.bag = this.bag.filter((item) => item.id !== id);
  }

  place(): Order | undefined {
    if (this.bag.length === 0) return;
    const order = { id: this.nextId++, items: this.bag, placedAt: this.now() };
    this.orders.unshift(order);
    this.bag = [];
    return order;
  }

  order = (id: number) => this.orders.find((order) => order.id === id);
  cancel = (id: number) => (this.orders = this.orders.filter((order) => order.id !== id));

  /** Orders make themselves as time passes. */
  step = (order: Order) => Math.min(steps.length - 1, Math.floor((this.now() - order.placedAt) / this.stepMs));
  isActive = (order: Order) => this.step(order) < steps.length - 1;
  get activeCount() {
    return this.orders.filter(this.isActive).length;
  }
}

export const itemPrice = (item: BagItem) => item.drink.price + sizes[item.size].extra + item.shots * 80;
export const total = (items: BagItem[]) => items.reduce((sum, item) => sum + itemPrice(item), 0);
export const money = (cents: number) => `$${(cents / 100).toFixed(2)}`;
export const describe = (item: BagItem) =>
  [
    sizes[item.size].label,
    item.milk === "none" ? "no milk" : `${milks[item.milk].toLowerCase()} milk`,
    item.shots > 0 && `${item.shots} extra ${item.shots === 1 ? "shot" : "shots"}`,
  ].filter(Boolean).join(", ");
