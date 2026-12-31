package dev.hypernative.map

/** Where the pictures of the map come from. */
data class MapTiles(
    /** Such as `https://tiles.example.com/{z}/{x}/{y}{r}.png?key=…`. `{r}` becomes `@2x` on a sharp screen. */
    val url: String,
    /** Who made the map, and the address that the name leads to. It is always shown: every service asks for it. */
    val attribution: Map<String, String>,
    /** The closest that the service has pictures for, 20 at most. */
    val maxZoom: Int = 19,
) {
    init {
        require(maxZoom in 1..20) { "maxZoom is from 1 to 20" }
    }

    internal fun address(zoom: Int, column: Int, row: Int, isSharp: Boolean): String = url
        .replace("{z}", "$zoom").replace("{x}", "$column").replace("{y}", "$row").replace("{r}", if (isSharp) "@2x" else "")
}
