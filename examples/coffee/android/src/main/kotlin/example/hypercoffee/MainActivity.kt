package example.hypercoffee

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import dev.hypernative.ui.HyperController
import dev.hypernative.ui.HyperView
import dev.hypernative.ui.Registry
import dev.hypernative.ui.pathIcon

class MainActivity : ComponentActivity() {
    private val hyper = HyperController()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Someone who returns to where they were has seen it already.
        if (savedInstanceState == null) hyper.open(intent)
        setContent {
            MaterialTheme(if (isSystemInDarkTheme()) dark else light) {
                HyperView(BuildConfig.SERVER, coffee, controller = hyper)
            }
        }
    }

    /** A link or notification, while the app runs. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        hyper.open(intent)
    }
}

/** The coffee shop's own components, on top of the built-in ones. */
private val coffee = Registry("coffee/1") {
    icon("cup", pathIcon("cup", "M20,3H4v10c0,2.21 1.79,4 4,4h6c2.21,0 4,-1.79 4,-4v-3h2c1.11,0 2,-0.9 2,-2V5c0,-1.11 -0.89,-2 -2,-2zM20,8h-2V5h2v3zM2,21h18v-2H2v2z"))
    icon("bell", pathIcon("bell", "M12,22c1.1,0 2,-0.9 2,-2h-4c0,1.1 0.9,2 2,2zM18,16v-5c0,-3.07 -1.63,-5.64 -4.5,-6.32V4c0,-0.83 -0.67,-1.5 -1.5,-1.5s-1.5,0.67 -1.5,1.5v0.68C7.64,5.36 6,7.92 6,11v5l-2,2v1h16v-1l-2,-2z"))

    component("drink-card") { node ->
        DrinkCard(
            name = node.string("name").orEmpty(), note = node.string("note").orEmpty(),
            price = node.string("price").orEmpty(), color = color(node.string("color")),
            cup = node.iconNamed("cup"), heart = if (node.bool("favorite")) node.iconNamed("heart-filled") else null,
        )
    }
    component("drink-hero") { node ->
        DrinkHero(color(node.string("color")), node.string("price").orEmpty(), node.iconNamed("cup"))
    }
    component("order-progress") { node ->
        val icons = listOf("check", "cup", "bell", "heart-filled").map(node::iconNamed)
        OrderProgress(node.int("step") ?: 0, node.string("label").orEmpty(), icons)
    }
    input("cup-size", default = { "m" }) { node ->
        CupSizePicker(node.value, node.iconNamed("cup"), onSelect = { node.value = it })
    }
}

private fun color(hex: String?) = Color(0xFF000000 or (hex?.toLongOrNull(16) ?: 0x888888))

private val light = lightColorScheme(
    primary = Color(0xFF7B4F2E), onPrimary = Color.White,
    primaryContainer = Color(0xFFFFDCC4), onPrimaryContainer = Color(0xFF2E1500),
    secondary = Color(0xFF745846), secondaryContainer = Color(0xFFF6DECD), onSecondaryContainer = Color(0xFF2A170B),
    surface = Color(0xFFFFF8F5), surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFFAF1EC),
    surfaceContainer = Color(0xFFF5EBE5), surfaceContainerHigh = Color(0xFFEFE5DF), surfaceContainerHighest = Color(0xFFE9DFD9),
    onSurface = Color(0xFF221A15), onSurfaceVariant = Color(0xFF52443B),
)

private val dark = darkColorScheme(
    primary = Color(0xFFF2BB92), onPrimary = Color(0xFF492810),
    primaryContainer = Color(0xFF633D22), onPrimaryContainer = Color(0xFFFFDCC4),
    secondary = Color(0xFFE3C0A9), secondaryContainer = Color(0xFF594233), onSecondaryContainer = Color(0xFFFFDCC4),
    surface = Color(0xFF19120D), surfaceContainerLowest = Color(0xFF2B221C), surfaceContainerLow = Color(0xFF19120D),
    surfaceContainer = Color(0xFF261E18), surfaceContainerHigh = Color(0xFF312822), surfaceContainerHighest = Color(0xFF3C332D),
    onSurface = Color(0xFFF0DFD7), onSurfaceVariant = Color(0xFFD6C3B7),
)
