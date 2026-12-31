import type { HyperElement } from "./element.ts";

export interface Option {
  value: string;
  label: string;
}

const optionOf = (element: HyperElement): Option =>
  ({ value: element.get("value") ?? "", label: element.get("label") ?? element.get("value") ?? "" });

export const optionsOf = (element: HyperElement): Option[] =>
  element.children.filter((child) => child.tag === "option").map(optionOf);

/** The element of an option, if it has a request. */
export const controlOf = (element: HyperElement, { value, label }: Option) =>
  element.children.find((child) => {
    const option = optionOf(child);
    return child.tag === "option" && child.request && option.value === value && option.label === label;
  });

export const contains = ({ label, value }: Option, text: string) =>
  [label, value].some((each) => each.toLowerCase().includes(text.trim().toLowerCase()));

/** Whether a text field asks the server for its options while the user types. */
export const fetchesSuggestions = (element: HyperElement) =>
  element.tag === "text-field" && element.request?.method === "GET" && element.get("target") === "this";

/** The first few options that fit what was typed. Those from a `get` were chosen by the server. */
export function suggestions(element: HyperElement, text: string): Option[] {
  if (!text.trim()) return [];
  const options = optionsOf(element);
  return (fetchesSuggestions(element) ? options : options.filter((option) => contains(option, text))).slice(0, 5);
}

/** What an input sends under its name: one value, or for a `multi-picker` any number. It holds one on each line. */
export const valuesOf = (element: HyperElement, value: string): string[] =>
  element.tag === "multi-picker" ? value.split("\n").filter(Boolean) : [value];

/** The names and values that a request has for an input. With a `marker`, a `multi-picker` says that it was there, even if it is empty. */
export function sentBy(element: HyperElement, name: string, value: string): [name: string, value: string][] {
  const marker = element.tag === "multi-picker" && element.get("marker");
  return [...(marker ? [marker] : []).map((each): [string, string] => [each, "true"]), ...valuesOf(element, value).map((each): [string, string] => [name, each])];
}

/** What the user typed, if it may be added to a `multi-picker` as a value of their own. */
export function customValue(element: HyperElement, text: string, chosen: readonly string[]): string | undefined {
  const typed = text.trim();
  const isKnown = [...optionsOf(element).flatMap(({ value, label }) => [value, label]), ...chosen]
    .some((each) => each.toLowerCase() === typed.toLowerCase());
  return element.get("custom") === "true" && typed && !isKnown ? typed : undefined;
}
