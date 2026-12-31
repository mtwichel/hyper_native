const docs = new URL("../", import.meta.url).href;
const repository = new URL("../../", import.meta.url).href;
const github = "https://github.com/mtwichel/hyper_native/blob/main/";

/** Points links between the Markdown files, which work on GitHub, at the pages of the site. */
export const links = (base) => ({
  name: "links",
  link(node, ctx) {
    const url = node.url.startsWith(`${github}docs/`) ? new URL(node.url.slice(github.length), repository)
      : /^([a-z]+:|[/#])/.test(node.url) ? undefined
      : new URL(node.url, ctx.fileURL);
    if (!url) return;
    const { hash } = url;
    url.hash = "";
    const page = url.href.startsWith(docs) && /^(.*?)\/?(README|index)?\.mdx?$/.exec(url.href.slice(docs.length));
    ctx.setProperty(node, "url", (page ? `${base}/${page[1]}/` : github + url.href.slice(repository.length)) + hash);
  },
});
