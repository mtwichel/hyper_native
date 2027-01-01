/**
 * Names something that middleware hands to routes, with its type. Each key is one of its own, whatever its
 * name, so nothing that a client sends can stand in for it.
 */
export class ValueKey<T> {
  /** Only for errors. */
  readonly name: string;
  private readonly type?: T;

  constructor(name: string) {
    this.name = name;
  }
}

/** What middleware has added to one request. */
export class Values {
  private values = new Map<ValueKey<any>, unknown>();

  set<T>(key: ValueKey<T>, value: T) {
    this.values.set(key, value);
  }

  has(key: ValueKey<any>) {
    return this.values.has(key);
  }

  /** Throws if no middleware has set it. */
  get<T>(key: ValueKey<T>): T {
    if (!this.values.has(key)) throw new Error(`No middleware has set "${key.name}" for this request.`);
    return this.values.get(key) as T;
  }
}
