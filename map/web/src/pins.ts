import type { Node } from "hyper-native-web";

/** A place that the server named. */
export interface Pin {
  key: string;
  node: Node;
  title: string;
  latitude: number;
  longitude: number;
  isSelected: boolean;
}

/** Those of a map, without the ones that have no place on it. */
export function pinsOf(map: Node): Pin[] {
  const seen = new Set<string>();
  return map.nodes("pin").flatMap((node, index) => {
    const latitude = node.number("latitude");
    const longitude = node.number("longitude");
    if (latitude === undefined || longitude === undefined || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return [];
    const { id } = node.element;
    const isNew = id !== undefined && !seen.has(id);
    if (isNew) seen.add(id);
    return [{ key: isNew ? `#${id}` : String(index), node, title: node.string("title") ?? node.words.pin, latitude, longitude, isSelected: node.boolean("selected") }];
  });
}
