import type { HyperElement } from "./element.ts";

const keyOf = (element: HyperElement) => element.id ?? element.request?.address;

/** What a control with `select` expects the server to answer. */
export class Guess {
  constructor(
    private group: string | undefined,
    /** What the selected element still has after the server has replaced it: its id, or the address it asks. */
    private key: string | undefined,
    private isOn: boolean,
    /** What it waits for before it is sent. */
    readonly turn: Promise<void> | undefined,
  ) {}

  finish = () => {};
  readonly finished = new Promise<void>((resolve) => (this.finish = resolve));

  isAbout(element: HyperElement) {
    if (this.group !== undefined) return element.get("group") === this.group;
    return element.get("group") === undefined && element.selectsItself && keyOf(element) === this.key;
  }
  isSelected(element: HyperElement) {
    return keyOf(element) === this.key && this.isOn;
  }
  isRival(other: Guess) {
    return this.isLike(other.group, other.key);
  }
  isLike(group: string | undefined, key: string | undefined) {
    return this.group === group && (group !== undefined || this.key === key);
  }
}

/** Lies on top of what the server sent, so taking a guess back shows what was there. */
export class Guesses {
  /** Those with a request running, the latest one last. */
  private waiting: Guess[] = [];
  /** Those that a later one of the same group has outdated. */
  private outdated = new Set<Guess>();

  isSelected(element: HyperElement): boolean {
    return this.waiting.findLast((each) => each.isAbout(element))?.isSelected(element) ?? element.isSelected;
  }

  start(element: HyperElement): Guess {
    const group = element.get("group");
    const key = keyOf(element);
    const turn = this.waiting.findLast((each) => each.isLike(group, key))?.finished;
    const guess = new Guess(group, key, group !== undefined || !this.isSelected(element), turn);
    this.waiting.push(guess);
    return guess;
  }

  /** Whether its answer still counts: not after that of a later one, and a failure not while a later one waits. */
  counts(guess: Guess, isSuccess: boolean) {
    const later = this.waiting.slice(this.waiting.indexOf(guess) + 1);
    return !this.outdated.has(guess) && (isSuccess || !later.some((each) => each.isRival(guess)));
  }

  end(guess: Guess) {
    guess.finish();
    this.waiting = this.waiting.filter((each) => each !== guess);
    this.outdated.delete(guess);
  }

  /** The server agrees. What it sends along comes on top of that. */
  confirm(guess: Guess, content: HyperElement): HyperElement {
    for (const each of this.waiting.slice(0, this.waiting.indexOf(guess))) if (each.isRival(guess)) this.outdated.add(each);
    this.waiting = this.waiting.filter((each) => each !== guess && !this.outdated.has(each));
    return select(content, guess);
  }
}

function select(element: HyperElement, guess: Guess): HyperElement {
  const children = element.children.map((child) => select(child, guess));
  const isAbout = guess.isAbout(element);
  if (!isAbout && children.every((child, index) => child === element.children[index])) return element;
  const attributes = isAbout ? { ...element.attributes, selected: String(guess.isSelected(element)) } : element.attributes;
  return element.with({ attributes, children });
}
