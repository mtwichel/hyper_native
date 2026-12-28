import { mount, Registry } from "hyper-native-web";
import "hyper-native-web/style.css";
import "./app.css";

/** This app's own components, on top of the built-in ones. */
const registry = new Registry("__SLUG__/1");

mount(document.body, { registry });
