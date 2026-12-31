# hyper-native-web-map

`<map>` and `<pin>` for the [web client](https://github.com/mtwichel/hyper_native/tree/main/web) of
[hyper_native](https://github.com/mtwichel/hyper_native), drawn with [Leaflet](https://leafletjs.com).

```ts
import { addMap } from "hyper-native-web-map";
import "hyper-native-web-map/style.css";

addMap(registry, {
  url: "https://tiles.example.com/{z}/{x}/{y}{r}.png?key=…",
  attribution: { "© OpenStreetMap": "https://www.openstreetmap.org/copyright" },
});
```

[The guide](https://mtwichel.github.io/hyper_native/map/) says where to get the pictures, and what the server sends.
