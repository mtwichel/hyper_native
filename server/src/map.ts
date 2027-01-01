/**
 * The types of `<map>` and `<pin>`, for a server whose apps have the map package. Without
 * `import "hyper-native/map"`, they are errors, as any other tag that the apps lack.
 */
export {};

declare module "hyper-native/jsx-runtime" {
  namespace JSX {
    interface IntrinsicElements {
      /** Holds `pin`s, also in a `slot`, and a `fallback` for apps without the package. */
      map: {
        id?: string;
        /** What a screen reader calls it. */
        label?: string;
        /** Width divided by height, 1.5 by default. */
        ratio?: number;
        children?: Child;
      };
      /** A place on a `map`. A tap runs its control. */
      pin: Omit<Control, "trigger" | "include" | "children"> & {
        /** In degrees, north of the equator. */
        latitude: number;
        /** In degrees, east of Greenwich. */
        longitude: number;
        title: string;
        selected?: boolean;
      };
    }
  }
}
