import { docsSchema } from "@astrojs/starlight/schema";
import { glob } from "astro/loaders";
import { defineCollection } from "astro:content";

export const collections = {
  docs: defineCollection({
    // Next to the site rather than in it, so that the guides can also be read on GitHub.
    loader: glob({
      base: ".",
      pattern: ["*.{md,mdx}", "{auth,components}/*.{md,mdx}"],
      generateId: ({ entry }) => entry.replace(/\.mdx?$/, "").replace(/(^|\/)(README|index)$/, "") || "index",
    }),
    schema: docsSchema(),
  }),
};
