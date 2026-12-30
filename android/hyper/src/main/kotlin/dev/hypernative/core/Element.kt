package dev.hypernative.core

import java.io.ByteArrayInputStream
import java.util.concurrent.atomic.AtomicInteger
import javax.xml.parsers.SAXParserFactory
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import org.xml.sax.helpers.DefaultHandler

/** One tag from the server. */
class Element internal constructor(
    val tag: String,
    val attributes: Map<String, String>,
    val children: List<Element>,
    val text: String,
    /**
     * Different for every element ever parsed, so state kept under it (a draft, a running
     * request) goes away when the server replaces the element.
     */
    internal val uid: Int = lastUid.incrementAndGet(),
) {
    operator fun get(name: String): String? = attributes[name]
    val id: String? get() = attributes["id"]

    internal fun with(
        attributes: Map<String, String> = this.attributes,
        children: List<Element> = this.children,
        text: String = this.text,
    ) = Element(tag, attributes, children, text, uid)

    /** The first match, from this element down. */
    internal fun first(predicate: (Element) -> Boolean): Element? {
        if (predicate(this)) return this
        return children.firstNotNullOfOrNull { it.first(predicate) }
    }

    internal companion object {
        private val lastUid = AtomicInteger()

        /** The tag of plain words among the markup inside a `text`, where their order matters. */
        const val WORDS = "#text"

        fun parse(data: ByteArray): Element {
            val builder = TreeBuilder()
            try {
                SAXParserFactory.newInstance().newSAXParser().parse(ByteArrayInputStream(data), builder)
            } catch (e: SAXParseException) {
                throw ProtocolException("Line ${e.lineNumber}: ${e.message}")
            } catch (e: SAXException) {
                throw ProtocolException(e.message ?: "The document is not XML.")
            }
            return builder.root ?: throw ProtocolException("The document is empty.")
        }
    }
}

/** The server broke the protocol. */
internal class ProtocolException(message: String) : Exception(message)

private class TreeBuilder : DefaultHandler() {
    private class Open(val tag: String, val attributes: Map<String, String>) {
        val children = mutableListOf<Element>()
        val text = StringBuilder()
    }

    var root: Element? = null
        private set
    private val open = ArrayDeque<Open>()

    override fun startElement(uri: String?, localName: String?, qName: String?, attributes: Attributes) {
        val named = (0 until attributes.length).associate { i ->
            attributes.getQName(i).ifEmpty { attributes.getLocalName(i) } to attributes.getValue(i)
        }
        keepWords()
        open.addLast(Open(qName.orEmpty().ifEmpty { localName.orEmpty() }, named))
    }

    /** Whether the innermost open element is inside a `text`, where even the space around words counts. */
    private val isInText get() = open.dropLast(1).any { it.tag == "text" }

    /** Inside a `text`, turns what was read since the last tag into an element of its own. */
    private fun keepWords() {
        val last = open.lastOrNull() ?: return
        if (last.text.isEmpty() || !(isInText || last.tag == "text")) return
        last.children += Element(Element.WORDS, emptyMap(), emptyList(), last.text.toString())
        last.text.clear()
    }

    /** Drops the space at both ends of a `text`, and keeps what is between its parts. */
    private fun trimmed(children: List<Element>) = children.mapIndexed { index, child ->
        if (child.tag != Element.WORDS) return@mapIndexed child
        var words = child.text
        if (index == 0) words = words.trimStart()
        if (index == children.lastIndex) words = words.trimEnd()
        child.with(text = words)
    }.filter { it.tag != Element.WORDS || it.text.isNotEmpty() }

    override fun characters(ch: CharArray, start: Int, length: Int) {
        open.lastOrNull()?.text?.append(ch, start, length)
    }

    override fun endElement(uri: String?, localName: String?, qName: String?) {
        if (open.last().children.isNotEmpty()) keepWords()
        val text = if (isInText) open.last().text else open.last().text.trim()
        val closed = open.removeLast()
        val children = if (closed.tag == "text") trimmed(closed.children) else closed.children
        val element = Element(closed.tag, closed.attributes, children, text.toString())
        val parent = open.lastOrNull()
        if (parent == null) root = element else parent.children += element
    }

    /** Documents never reach outside themselves. */
    override fun resolveEntity(publicId: String?, systemId: String?) =
        InputSource(ByteArrayInputStream(ByteArray(0)))

    override fun fatalError(e: SAXParseException): Unit = throw e
}
