import type { ServerTheme, ThemeColor } from "../core/theme.ts";

const variables: Record<string, string> = {
  accent: "--hyper-accent", background: "--hyper-background", row: "--hyper-surface", secondary: "--hyper-muted",
  bar: "--hyper-bar", "on-bar": "--hyper-on-bar",
  success: "--hyper-success", warning: "--hyper-warning", danger: "--hyper-danger",
};

/** Black or white, whichever is easier to read on a `#rrggbb`. */
export function readableOn(color: string) {
  const [red, green, blue] = [1, 3, 5].map((at) => {
    const part = parseInt(color.slice(at, at + 2), 16) / 255;
    return part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.179 ? "#000" : "#fff";
}

/** Sets the server's colors on the page itself, where they win over the app's own style sheet. */
export class PageColors {
  private shown?: ServerTheme;
  private names: string[] = [];

  update(theme: ServerTheme) {
    if (theme === this.shown) return;
    this.remove();
    this.shown = theme;
    for (const [name, color] of theme) {
      if (Object.hasOwn(variables, name)) this.set(variables[name], color);
      const on = { light: readableOn(color.light), dark: readableOn(color.dark) };
      if (name === "accent") this.set("--hyper-on-accent", on);
      if (name === "bar" && !theme.has("on-bar")) this.set("--hyper-on-bar", on);
    }
  }

  remove() {
    for (const name of this.names) document.documentElement.style.removeProperty(name);
    this.names = [];
    this.shown = undefined;
  }

  private set(name: string, { light, dark }: ThemeColor) {
    document.documentElement.style.setProperty(name, `light-dark(${light}, ${dark})`);
    this.names.push(name);
  }
}
