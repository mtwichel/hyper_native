import type { HyperElement } from "./element.ts";

/** Both as `#rrggbb`. */
export interface ThemeColor {
  light: string;
  dark: string;
}

/** The colors in a `<theme>`, by name. Whatever it leaves out stays as the app has it. */
export type ServerTheme = ReadonlyMap<string, ThemeColor>;

const isColor = (text: string | undefined): text is string => /^#[0-9a-f]{6}$/i.test(text ?? "");

/** Leaves out a color that can't be read, so that one mistake doesn't cost the others. */
export function parseTheme(root: HyperElement): ServerTheme {
  const colors = new Map<string, ThemeColor>();
  for (const element of root.children) {
    const name = element.get("name");
    const light = element.get("value");
    const dark = element.get("dark") ?? light;
    if (element.tag === "color" && name && isColor(light) && isColor(dark)) colors.set(name, { light, dark });
  }
  return colors;
}
