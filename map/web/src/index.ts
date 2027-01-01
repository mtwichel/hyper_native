import { h, svgIcon, type Component, type Node, type Registry } from "hyper-native-web";
import * as L from "leaflet";
import { pinsOf, type Pin } from "./pins.ts";

/** Where the pictures of the map come from. */
export interface MapTiles {
  /** Such as `https://tiles.example.com/{z}/{x}/{y}{r}.png?key=…`. `{r}` becomes `@2x` on a sharp screen. */
  url: string;
  /** Who made the map, and the address that the name leads to. It is always shown: every service asks for it. */
  attribution: Record<string, string>;
  /** The closest that the service has pictures for. */
  maxZoom?: number;
}

/** Draws `<map>` and the `<pin>`s in it with Leaflet. */
export function addMap(registry: Registry, tiles: MapTiles): Registry {
  return registry.component("map", (node) => drawMap(node, tiles), { handlesTaps: true });
}

const shape = "M12,2C8.13,2 5,5.13 5,9c0,5.25 7,13 7,13s7,-7.75 7,-13c0,-3.87 -3.13,-7 -7,-7zM12,11.5c-1.38,0 -2.5,-1.12 -2.5,-2.5s1.12,-2.5 2.5,-2.5 2.5,1.12 2.5,2.5 -1.12,2.5 -2.5,2.5z";
/** Close enough to find one place, with its street around it. */
const closest = 15;

function drawMap(node: Node, tiles: MapTiles): ReturnType<Component> {
  const element = h("div", { class: "h-map", role: "group" });
  const map = L.map(element, {
    // Otherwise the page stops scrolling when the pointer comes over the map.
    scrollWheelZoom: false,
    maxZoom: tiles.maxZoom ?? 19,
  });
  map.attributionControl.setPrefix(false);
  L.tileLayer(tiles.url, {
    maxZoom: tiles.maxZoom ?? 19,
    attribution: Object.entries(tiles.attribution)
      .map(([name, href]) => h("a", { href, target: "_blank", rel: "noopener" }, name).outerHTML).join(" "),
  }).addTo(map);
  map.setView([0, 0], 1);

  const markers = new Map<string, { marker: L.Marker; show: (pin: Pin) => void }>();
  let hasFitted = false;
  /** Once, as soon as there are pins and a size. After that, the camera is the user's. */
  const fit = () => {
    const { x, y } = map.getSize();
    if (hasFitted || !markers.size || !x || !y) return;
    hasFitted = true;
    const places = [...markers.values()].map(({ marker }) => marker.getLatLng());
    // Room above, since a pin stands on its place.
    map.fitBounds(L.latLngBounds(places), { paddingTopLeft: [32, 56], paddingBottomRight: [32, 32], maxZoom: closest, animate: false });
  };

  const addMarker = (pin: Pin) => {
    const button = h("button", { type: "button", onclick: (event: MouseEvent) => {
      // A drag of the map that began on a pin. The keyboard has no `detail`.
      if (event.detail && (map.dragging as unknown as { moved(): boolean }).moved()) return;
      if (current.node.isTappable) current.node.perform();
    } }, svgIcon(shape));
    const title = h("span", { class: "h-pin-title", "aria-hidden": "true" });
    const holder = h("div", { class: "h-pin", ondblclick: (event: Event) => event.stopPropagation() }, button, title);
    let current = pin;
    const marker = L.marker([pin.latitude, pin.longitude], {
      // The button in it has the taps and the keyboard.
      interactive: false, keyboard: false,
      icon: L.divIcon({ html: holder, className: "h-pin-place", iconSize: [44, 44], iconAnchor: [22, 44] }),
    }).addTo(map);
    // Someone who goes through the pins with the keyboard sees each.
    button.addEventListener("focus", () => map.panInside(marker.getLatLng(), { paddingTopLeft: [32, 56], paddingBottomRight: [32, 32] }));
    const show = (pin: Pin) => {
      current = pin;
      marker.setLatLng([pin.latitude, pin.longitude]);
      marker.setZIndexOffset(pin.isSelected ? 1000 : 0);
      title.textContent = pin.title;
      holder.classList.toggle("h-selected", pin.isSelected);
      button.setAttribute("aria-label", pin.title);
      if (pin.node.isTappable) button.removeAttribute("aria-disabled");
      else button.setAttribute("aria-disabled", "true");
      if (pin.isSelected) button.setAttribute("aria-current", "true");
      else button.removeAttribute("aria-current");
    };
    markers.set(pin.key, { marker, show });
    return show;
  };

  const update = () => {
    element.setAttribute("aria-label", node.string("label") ?? node.words.map);
    const ratio = node.number("ratio") ?? 0;
    element.style.aspectRatio = String(ratio > 0 ? ratio : 1.5);
    const pins = pinsOf(node);
    const keys = new Set(pins.map((pin) => pin.key));
    for (const [key, { marker }] of markers) {
      if (keys.has(key)) continue;
      marker.remove();
      markers.delete(key);
    }
    for (const pin of pins) (markers.get(pin.key)?.show ?? addMarker(pin))(pin);
    fit();
  };
  const observer = new ResizeObserver(() => {
    map.invalidateSize({ animate: false });
    fit();
  });
  observer.observe(element);
  update();
  return {
    element, update,
    remove: () => {
      observer.disconnect();
      map.remove();
    },
  };
}
