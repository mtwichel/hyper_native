import type { Control } from "hyper-native";

/** The component the app registers, in examples/payments/ios. */
declare module "hyper-native/jsx-runtime" {
  namespace JSX {
    interface IntrinsicElements {
      "payment-button": Control & { label: string; merchant: string; "publishable-key": string; "client-secret": string };
    }
  }
}
