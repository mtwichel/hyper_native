import { satteri } from "@astrojs/markdown-satteri";
import starlight from "@astrojs/starlight";
import { defineConfig } from "astro/config";
import { links } from "./src/links.mjs";

const base = "/hyper_native";
const group = (label, folder, pages) => ({ label, items: pages.map((page) => `${folder}/${page}`) });

export default defineConfig({
  site: "https://mtwichel.github.io",
  base,
  devToolbar: { enabled: false },
  markdown: { processor: satteri({ mdastPlugins: [links(base)] }) },
  // The previews run the web client of this repository.
  vite: { server: { fs: { allow: [".."] } } },
  integrations: [
    starlight({
      title: "hyper_native",
      description: "htmx's model for native apps: a server sends markup, and each client draws it with native components.",
      social: [{ icon: "github", label: "GitHub", href: "https://github.com/mtwichel/hyper_native" }],
      customCss: ["./src/site.css"],
      sidebar: [
        { label: "Start here", items: ["start", "own-components", "looks", "words"] },
        {
          label: "Components",
          items: [
            "components",
            group("Structure", "components", ["app", "accessory", "screen", "toolbar", "search"]),
            group("Layout", "components", ["column", "row", "card", "carousel", "list", "grid", "section", "slot", "spacer"]),
            group("Content", "components", [
              "text", "icon", "image", "code-image", "video", "avatar", "item", "badge", "chip", "banner", "progress", "countdown", "empty",
            ]),
            group("Actions", "components", ["button", "menu", "swipe-actions"]),
            group("Input", "components", [
              "form", "text-field", "text-area", "date-field", "file-field", "toggle", "picker", "multi-picker", "stepper", "hidden",
            ]),
          ],
        },
        {
          label: "Guides",
          items: [{ label: "Signing in", items: ["auth", "auth/cookies", "auth/visitors", "auth/browser", "auth/firebase", "auth/supabase", "auth/tokens"] }, "links", "push", "reminders", "location", "events", "map", "payments", "server"],
        },
        { label: "Reference", items: ["protocol"] },
      ],
    }),
  ],
});
