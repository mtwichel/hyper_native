package __ID__

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import dev.hypernative.ui.HyperController
import dev.hypernative.ui.HyperView
import dev.hypernative.ui.Registry

class MainActivity : ComponentActivity() {
    private val hyper = HyperController()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Someone who returns to where they were has seen it already.
        if (savedInstanceState == null) hyper.open(intent)
        setContent {
            MaterialTheme(if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                HyperView(BuildConfig.SERVER, registry, controller = hyper)
            }
        }
    }

    /** A link or notification, while the app runs. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        hyper.open(intent)
    }
}

/** This app's own components, on top of the built-in ones. */
private val registry = Registry("__SLUG__/1") {
}
