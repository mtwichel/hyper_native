import { h, svgIcon, type Component, type Node } from "hyper-native-web";

export const cup = "M20,3H4v10c0,2.21 1.79,4 4,4h6c2.21,0 4,-1.79 4,-4v-3h2c1.11,0 2,-0.9 2,-2V5c0,-1.11 -0.89,-2 -2,-2zM20,8h-2V5h2v3zM2,21h18v-2H2v2z";
const heart = "M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z";
const check = "M9,16.17L4.83,12l-1.42,1.41L9,19 21,7l-1.41,-1.41z";
const bell = "M12,22c1.1,0 2,-0.9 2,-2h-4c0,1.1 0.9,2 2,2zM18,16v-5c0,-3.07 -1.63,-5.64 -4.5,-6.32V4c0,-0.83 -0.67,-1.5 -1.5,-1.5s-1.5,0.67 -1.5,1.5v0.68C7.64,5.36 6,7.92 6,11v5l-2,2v1h16v-1l-2,-2z";
const thumb = "M1,21h4V9H1v12zM23,10c0,-1.1 -0.9,-2 -2,-2h-6.31l0.95,-4.57 0.03,-0.32c0,-0.41 -0.17,-0.79 -0.44,-1.06L14.17,1 7.59,7.59C7.22,7.95 7,8.45 7,9v10c0,1.1 0.9,2 2,2h9c0.83,0 1.54,-0.5 1.84,-1.22l3.02,-7.05c0.09,-0.23 0.14,-0.47 0.14,-0.73v-2z";

/** The server gives the drink's own color. */
function withColor<Element extends HTMLElement>(element: Element, node: Node) {
  const color = node.string("color") ?? "";
  element.style.setProperty("--drink", /^[0-9a-f]{6}$/i.test(color) ? `#${color}` : "#888");
  return element;
}

export const drinkCard: Component = (node) => {
  const favorite = node.boolean("favorite") && h("span", { class: "favorite", role: "img", "aria-label": "Favorite" }, svgIcon(heart));
  return h("div", { class: "drink-card" },
    withColor(h("div", { class: "drink-tile" }, svgIcon(cup)), node),
    h("div", { class: "drink-text" },
      h("div", { class: "drink-name" }, node.string("name"), favorite),
      h("div", { class: "drink-note" }, node.string("note"))),
    h("div", { class: "drink-price" }, node.string("price")));
};

export const drinkHero: Component = (node) =>
  withColor(h("div", { class: "drink-hero" }, svgIcon(cup), h("span", {}, node.string("price"))), node);

/** Keeps its element, so that it animates from one step to the next. */
export const orderProgress: Component = (node) => {
  const dots = [check, cup, bell, thumb].map((icon) => h("span", { class: "dot" }, svgIcon(icon)));
  const label = h("p", { "aria-live": "polite" });
  const element = h("div", { class: "order-progress" },
    h("div", { class: "dots", "aria-hidden": "true" }, ...dots.flatMap((dot, index) => (index ? [h("span", { class: "line" }), dot] : [dot]))),
    label);
  const update = () => {
    const step = node.number("step") ?? 0;
    dots.forEach((dot, index) => {
      dot.classList.toggle("done", index <= step);
      dot.classList.toggle("current", index === step);
      dot.previousElementSibling?.classList.toggle("done", index <= step);
    });
    label.textContent = node.string("label") ?? "";
  };
  update();
  return { element, update };
};

/** A custom input. Its value is submitted with the form, like a built-in one. */
export const cupSize: Component = (node) => {
  const sizes = [["s", "Small", 24], ["m", "Medium", 32], ["l", "Large", 40]] as const;
  const group = `cup-${node.element.uid}`;
  const inputs = sizes.map(([value]) => h("input", { type: "radio", name: group, value, onchange: () => (node.value = value) }));
  const element = h("div", { class: "cup-size", role: "radiogroup", "aria-label": "Size" },
    ...sizes.map(([, label, size], index) => {
      const icon = svgIcon(cup);
      icon.style.width = icon.style.height = `${size}px`;
      return h("label", {}, inputs[index], h("span", { class: "cup" }, icon), label);
    }));
  const update = () => inputs.forEach((input) => (input.checked = input.value === node.value));
  update();
  return { element, update };
};
