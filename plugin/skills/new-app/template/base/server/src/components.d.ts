// The types of this app's own components. Each one also needs registering in every client.
import type { Control } from "hyper-native";

declare module "hyper-native/jsx-runtime" {
  namespace JSX {
    interface IntrinsicElements {
      // "price-tag": Control & { amount: string };
    }
  }
}
