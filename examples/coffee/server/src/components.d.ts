import type { Child, Control } from "hyper-native";

/** The components the coffee app registers, in examples/coffee/ios. */
declare module "hyper-native/jsx-runtime" {
  namespace JSX {
    interface IntrinsicElements {
      "drink-card": Control & { name: string; note: string; price: string; color: string; favorite?: boolean };
      "drink-hero": Control & { color: string; price: string };
      "cup-size": Control & { name: string; value: string };
      "order-progress": Control & { step: number; label: string };
      /**
       * Not registered in the app, to show what happens then.
       * @missing
       */
      "loyalty-map": { children?: Child };
    }
  }
}
