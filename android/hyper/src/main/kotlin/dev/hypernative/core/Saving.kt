package dev.hypernative.core

/**
 * Where the user is, as XML: every stack and sheet by URL, and what they entered but have not
 * sent. No content, since the server has a newer copy.
 *
 * ```xml
 * <saved tab="menu">
 *   <layer tab="menu">
 *     <screen key="1" url="http://…/menu" title="Menu"/>
 *     <screen key="4" url="http://…/menu/latte" title="Latte"/>
 *     <layer style="sheet"><screen …><input key="customise/name" value="Zoe"/></screen></layer>
 *   </layer>
 * </saved>
 * ```
 */
internal fun Layer.saved(tab: String?, input: (Screen) -> Map<String, String>): Element = element(
    "layer",
    mapOf("tab" to tab, "style" to style.name.lowercase()),
    screens.map { screen ->
        element(
            "screen", mapOf(
                "key" to "${screen.key}", "url" to "${screen.url}", "title" to screen.title,
                "linked" to if (screen.isLinked) "true" else null,
            ),
            input(screen).map { (key, value) -> element("input", mapOf("key" to key, "value" to value)) },
        )
    } + listOfNotNull(presented?.saved(tab = null, input)),
)

internal fun element(tag: String, attributes: Map<String, String?>, children: List<Element> = emptyList()) =
    Element(tag, buildMap { attributes.forEach { (name, value) -> if (value != null) put(name, value) } }, children, text = "")

/** Only for elements without text. */
internal fun Element.toXml(): String = buildString {
    append('<', tag)
    for ((name, value) in attributes) {
        append(' ', name, "=\"")
        for (c in value) if (c in "<>&\"" || c < ' ') append("&#", c.code, ";") else append(c)
        append('"')
    }
    append('>')
    children.forEach { append(it.toXml()) }
    append("</", tag, '>')
}
private fun StringBuilder.append(vararg parts: Any) = parts.forEach { append(it.toString()) }
