package dev.hypernative.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/** An icon from the `d` of a 24 by 24 SVG path. */
fun pathIcon(name: String, path: String): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(addPathNodes(path), fill = SolidColor(Color.Black))
        .build()

internal val coreIcons = mapOf(
    "add" to Icons.Default.Add,
    "back" to Icons.AutoMirrored.Default.ArrowBack,
    "bag" to Icons.Outlined.ShoppingCart,
    "check" to Icons.Default.Check,
    "close" to Icons.Default.Close,
    "edit" to Icons.Outlined.Edit,
    "forward" to Icons.AutoMirrored.Default.ArrowForward,
    "heart" to Icons.Outlined.FavoriteBorder,
    "heart-filled" to Icons.Default.Favorite,
    "home" to Icons.Outlined.Home,
    "info" to Icons.Outlined.Info,
    "more" to Icons.Default.MoreVert,
    "person" to Icons.Outlined.Person,
    "search" to Icons.Default.Search,
    "settings" to Icons.Outlined.Settings,
    "share" to Icons.Default.Share,
    "trash" to Icons.Outlined.Delete,
    // From Google's Material Icons (Apache 2.0), which the library above has only some of.
    "card" to pathIcon("card", "M20,4H4c-1.11,0 -1.99,0.89 -1.99,2L2,18c0,1.11 0.89,2 2,2h16c1.11,0 2,-0.89 2,-2V6c0,-1.11 -0.89,-2 -2,-2zM20,18H4v-6h16v6zM20,8H4V6h16v2z"),
    "filter" to pathIcon("filter", "M10,18h4v-2h-4v2zM3,6v2h18V6H3zM6,13h12v-2H6v2z"),
    "question" to pathIcon("question", "M12,2C6.48,2 2,6.48 2,12s4.48,10 10,10 10,-4.48 10,-10S17.52,2 12,2zM13,19h-2v-2h2v2zM15.07,11.25l-0.9,0.92C13.45,12.9 13,13.5 13,15h-2v-0.5c0,-1.1 0.45,-2.1 1.17,-2.83l1.24,-1.26c0.37,-0.36 0.59,-0.86 0.59,-1.41 0,-1.1 -0.9,-2 -2,-2s-2,0.9 -2,2H8c0,-2.21 1.79,-4 4,-4s4,1.79 4,4c0,0.88 -0.36,1.68 -0.93,2.25z"),
    "receipt" to pathIcon("receipt", "M18,17H6v-2h12v2zM18,13H6v-2h12v2zM18,9H6V7h12v2zM3,22l1.5,-1.5L6,22l1.5,-1.5L9,22l1.5,-1.5L12,22l1.5,-1.5L15,22l1.5,-1.5L18,22l1.5,-1.5L21,22V2l-1.5,1.5L18,2l-1.5,1.5L15,2l-1.5,1.5L12,2l-1.5,1.5L9,2 7.5,3.5 6,2 4.5,3.5 3,2v20z"),
)

/** Icons by name. One of [pathIcons] is made when it is first needed. */
internal class IconSet {
    private val made = coreIcons.toMutableMap()

    operator fun get(name: String?): ImageVector? =
        made[name] ?: pathIcons[name]?.let { path -> pathIcon(name!!, path).also { made[name] = it } }

    fun getValue(name: String): ImageVector = get(name)!!

    operator fun set(name: String, image: ImageVector) {
        made[name] = image
    }
}
