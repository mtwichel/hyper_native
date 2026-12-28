import { mount, Registry } from "hyper-native-web";
import "hyper-native-web/style.css";
import "./coffee.css";
import { cup, cupSize, drinkCard, drinkHero, orderProgress } from "./components.ts";

/** The coffee shop's own components, on top of the built-in ones. */
const registry = new Registry("coffee/1")
  .icon("cup", cup)
  .component("drink-card", drinkCard)
  .component("drink-hero", drinkHero)
  .component("order-progress", orderProgress)
  .input("cup-size", cupSize, () => "m");

mount(document.body, { registry });
