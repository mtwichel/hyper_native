package dev.hypernative.ui

import android.animation.ValueAnimator
import android.content.Context
import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import dev.hypernative.core.Playback
import dev.hypernative.core.clock
import dev.hypernative.core.isTappable
import dev.hypernative.core.stretch
import java.io.File
import java.net.URI
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.delay

@Composable
internal fun VideoView(node: Node) {
    val url = remember(node.string("src"), node.screen.url) { node.url("src") }
    // Another address is another video.
    key(url) { VideoView(node, url) }
}

@Composable
private fun VideoView(node: Node, url: URI?) {
    val context = LocalContext.current
    val poster = remember(node.string("poster"), node.screen.url) { node.url("poster") }
    val isAutomatic = node.bool("autoplay")
    // One that already does something leaves the taps to that.
    val hasControls = node.string("controls") != "none" && !node.element.isTappable
    val covers = node.string("fit") == "cover"
    val label = node.string("label")

    // A list drops what is out of view, and it should go on from there.
    var position by rememberSaveable { mutableLongStateOf(0) }
    val playback = remember { Playback(isAutomatic, movesLess = !ValueAnimator.areAnimatorsEnabled()) }
    // With a poster nothing is loaded until it plays.
    var clip by remember { mutableStateOf(if (url != null && poster == null) Clip(context, url, isAutomatic, position) else null) }
    DisposableEffect(Unit) {
        onDispose {
            clip?.let {
                position = if (it.hasEnded) 0 else it.player.currentPosition
                it.player.release()
            }
        }
    }
    val play = {
        if (url != null) (clip ?: Clip(context, url, isAutomatic, position).also { clip = it }).player.play()
    }

    var isInView by remember { mutableStateOf(false) }
    var isFullScreen by remember { mutableStateOf(false) }
    val state by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val isVisible = state.isAtLeast(Lifecycle.State.STARTED) && (isInView || isFullScreen) &&
        node.screen === node.session.app.visibleScreen
    LaunchedEffect(isVisible) {
        when (playback.follow(isVisible, isPlaying = clip?.player?.playWhenReady == true)) {
            Playback.Action.Play -> play()
            Playback.Action.Pause -> clip?.player?.pause()
            null -> {}
        }
    }
    val loops = node.bool("loop")
    LaunchedEffect(clip, loops) { clip?.player?.repeatMode = if (loops) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF }

    val hasFailed = url == null || clip?.hasFailed == true
    val scheme = MaterialTheme.colorScheme
    Box(
        Modifier.fillMaxWidth()
            .aspectRatio(node.float("ratio")?.takeIf { it > 0 } ?: (16f / 9))
            .onGloballyPositioned {
                val (shown, all) = it.boundsInWindow() to it.size
                isInView = shown.width * shown.height >= all.width * all.height * 0.2f && all != IntSize.Zero
            }
            .clip(if (node.string("shape") == "rounded") MaterialTheme.shapes.medium else RectangleShape)
            .background(if (hasFailed || (clip?.hasStarted != true && poster == null)) scheme.surfaceContainerHigh else Color.Black)
            .semantics { if (label != null) contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        val current = clip
        when {
            hasFailed -> Icon(noVideo, contentDescription = null, tint = scheme.onSurfaceVariant)
            // While it is full screen, the picture is there.
            isFullScreen -> {}
            else -> {
                if (current != null) Picture(current, covers)
                if (poster != null && current?.hasStarted != true) {
                    RemoteImage(poster, null, Modifier.fillMaxSize(), if (covers) ContentScale.Crop else ContentScale.Fit)
                }
                if (hasControls) Controls(current, play, isFullScreen = false) { isFullScreen = true }
            }
        }
    }
    val current = clip
    if (isFullScreen && current != null) {
        Dialog({ isFullScreen = false }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
            Box(
                Modifier.fillMaxSize().background(Color.Black).semantics { if (label != null) contentDescription = label },
                contentAlignment = Alignment.Center,
            ) {
                Picture(current, covers = false)
                Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.Center) {
                    Controls(current, play, isFullScreen = true) { isFullScreen = false }
                }
            }
        }
    }
}

/** One video and what it is doing. */
@OptIn(UnstableApi::class)
private class Clip(context: Context, url: URI, isMuted: Boolean, position: Long) : Player.Listener {
    var isPlaying by mutableStateOf(false)
        private set
    var isBuffering by mutableStateOf(false)
        private set
    var isMuted by mutableStateOf(isMuted)
        private set
    var hasStarted by mutableStateOf(false)
        private set
    var hasFailed by mutableStateOf(false)
        private set
    var hasEnded by mutableStateOf(false)
        private set
    var ratio by mutableFloatStateOf(0f)
        private set
    var duration by mutableLongStateOf(0)
        private set

    private var avoidsHardware = false

    val player: ExoPlayer = ExoPlayer.Builder(
        context.applicationContext,
        DefaultRenderersFactory(context.applicationContext).setEnableDecoderFallback(true).setMediaCodecSelector { type, isSecure, isTunneling ->
            val decoders = MediaCodecSelector.DEFAULT.getDecoderInfos(type, isSecure, isTunneling)
            if (avoidsHardware) decoders.sortedBy { it.hardwareAccelerated } else decoders
        },
    ).setMediaSourceFactory(DefaultMediaSourceFactory(Kept.source(context.applicationContext))).build()

    init {
        // It calls back from in here, so it has to be kept by now.
        player.addListener(this)
        player.volume = if (isMuted) 0f else 1f
        listenForOthers()
        // Such as when the headphones are pulled out.
        player.setHandleAudioBecomingNoisy(true)
        player.setMediaItem(MediaItem.fromUri(url.toString()), position)
        player.prepare()
    }

    /** One without sound goes along with the user's music. Any other takes its turn. */
    private fun listenForOthers() = player.setAudioAttributes(
        AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), !isMuted,
    )

    fun showIn(view: TextureView) {
        player.setVideoTextureView(view)
        // Once at its end, it draws nothing on another surface by itself.
        if (hasEnded) player.seekTo(maxOf(duration - 1, 0))
    }

    fun toggle() {
        if (player.currentPosition >= duration - 1) player.seekTo(0)
        if (player.playWhenReady && !hasEnded) player.pause() else player.play()
    }

    fun toggleSound() {
        isMuted = !isMuted
        player.volume = if (isMuted) 0f else 1f
        listenForOthers()
    }

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
        isPlaying = playWhenReady && !hasEnded
    }

    override fun onPlaybackStateChanged(state: Int) {
        hasEnded = state == Player.STATE_ENDED
        isBuffering = state == Player.STATE_BUFFERING
        isPlaying = player.playWhenReady && !hasEnded
        duration = player.duration.takeIf { it != C.TIME_UNSET } ?: 0
        if (state == Player.STATE_READY && player.playWhenReady) hasStarted = true
        // Or it would start again when it comes back into view.
        if (hasEnded) player.pause()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        if (isPlaying) hasStarted = true
    }

    override fun onVideoSizeChanged(size: VideoSize) {
        ratio = if (size.height == 0) 0f else size.width * size.pixelWidthHeightRatio / size.height
    }

    override fun onPlayerError(error: PlaybackException) {
        val isDecoder = error.errorCode in PlaybackException.ERROR_CODE_DECODER_INIT_FAILED..PlaybackException.ERROR_CODE_DECODING_RESOURCES_RECLAIMED
        // The decoder of a phone, and of an emulator above all, can fail at what Android's own can do.
        if (isDecoder && !avoidsHardware) {
            avoidsHardware = true
            player.prepare()
        } else {
            hasFailed = true
        }
    }
}

/** Keeps what was played for as long as the app runs, or a clip that loops would be loaded for every round. */
@OptIn(UnstableApi::class)
private object Kept {
    private var cache: SimpleCache? = null

    fun source(context: Context): DataSource.Factory {
        val cache = cache ?: run {
            val folder = File(context.cacheDir, "hyper-videos")
            val database = StandaloneDatabaseProvider(context)
            SimpleCache.delete(folder, database)
            SimpleCache(folder, LeastRecentlyUsedCacheEvictor(100L * 1024 * 1024), database).also { cache = it }
        }
        return CacheDataSource.Factory().setCache(cache).setUpstreamDataSourceFactory(DefaultDataSource.Factory(context))
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }
}

@Composable
private fun Picture(clip: Clip, covers: Boolean) {
    var box by remember { mutableStateOf(IntSize.Zero) }
    Box(Modifier.fillMaxSize().clipToBounds().onSizeChanged { box = it }) {
        AndroidView(
            factory = { TextureView(it).also(clip::showIn) },
            modifier = Modifier.fillMaxSize().graphicsLayer {
                val (x, y) = stretch(clip.ratio, if (box.height == 0) 0f else box.width.toFloat() / box.height, covers)
                scaleX = x
                scaleY = y
                // Nothing to see until its shape is known.
                alpha = if (clip.ratio == 0f) 0f else 1f
            },
            onRelease = clip.player::clearVideoTextureView,
            // A clip without sound must not keep the screen on.
            update = { it.keepScreenOn = clip.isPlaying && !clip.isMuted },
        )
    }
}

@Composable
private fun BoxScope.Controls(clip: Clip?, play: () -> Unit, isFullScreen: Boolean, onFullScreen: () -> Unit) {
    val words = LocalSession.current.app.words
    if (clip?.hasStarted != true) {
        Box(Modifier.fillMaxSize().clickable(onClickLabel = words.play, onClick = play), contentAlignment = Alignment.Center) {
            Box(Modifier.size(64.dp).background(Color.Black.copy(alpha = 0.55f), CircleShape), contentAlignment = Alignment.Center) {
                if (clip?.isPlaying == true) CircularProgressIndicator(Modifier.size(32.dp), color = Color.White)
                else Icon(playIcon, contentDescription = words.play, Modifier.size(36.dp), tint = Color.White)
            }
        }
        return
    }
    val isBrowsing = isScreenReaderOn()
    var isShown by remember { mutableStateOf(true) }
    // Counts what the user does, since each keeps the controls there a little longer.
    var touches by remember { mutableLongStateOf(0) }
    var position by remember { mutableLongStateOf(clip.player.currentPosition) }
    var dragged by remember { mutableStateOf<Float?>(null) }
    val mayHide = clip.isPlaying && dragged == null && !isBrowsing
    LaunchedEffect(touches, mayHide) {
        if (mayHide) {
            delay(3.seconds)
            isShown = false
        } else {
            isShown = true
        }
    }
    LaunchedEffect(isShown, clip.isPlaying) {
        while (isShown) {
            position = clip.player.currentPosition
            if (!clip.isPlaying) break
            delay(250.milliseconds)
        }
    }
    Box(
        Modifier.fillMaxSize().clickable(
            remember { MutableInteractionSource() }, indication = null, onClickLabel = if (isShown) words.hideControls else words.showControls,
        ) {
            isShown = !isShown || !clip.isPlaying
            touches++
        },
    )
    if (clip.isPlaying && clip.isBuffering) CircularProgressIndicator(color = Color.White)
    if (!isShown) return
    val duration = clip.duration.coerceAtLeast(1)
    Row(
        Modifier.align(Alignment.BottomCenter).fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f))))
            .padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        fun touched(action: () -> Unit) = { touches++; action() }
        ControlButton(if (clip.isPlaying) pauseIcon else playIcon, if (clip.isPlaying) words.pause else words.play, touched(clip::toggle))
        val shown = dragged?.let { (it * duration).toLong() } ?: position
        Slider(
            value = dragged ?: (position.toFloat() / duration).coerceIn(0f, 1f),
            onValueChange = { dragged = it },
            onValueChangeFinished = {
                dragged?.let {
                    position = (it * duration).toLong()
                    clip.player.seekTo(position)
                }
                dragged = null
                touches++
            },
            modifier = Modifier.weight(1f).semantics { contentDescription = words.position },
            colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Color.White, inactiveTrackColor = Color.White.copy(alpha = 0.35f)),
        )
        Text(
            "${clock(shown)} / ${clock(clip.duration)}", Modifier.padding(horizontal = 8.dp),
            color = Color.White, style = MaterialTheme.typography.labelMedium, maxLines = 1,
        )
        ControlButton(if (clip.isMuted) mutedIcon else soundIcon, if (clip.isMuted) words.soundOn else words.soundOff, touched(clip::toggleSound))
        ControlButton(if (isFullScreen) smallIcon else largeIcon, if (isFullScreen) words.leaveFullScreen else words.fullScreen, onFullScreen)
    }
}

@Composable
private fun ControlButton(icon: ImageVector, label: String, onClick: () -> Unit) =
    IconButton(onClick) { Icon(icon, contentDescription = label, tint = Color.White) }

/** Then nothing may disappear by itself. */
@Composable
private fun isScreenReaderOn(): Boolean {
    val context = LocalContext.current
    return remember { context.getSystemService(android.view.accessibility.AccessibilityManager::class.java)?.isTouchExplorationEnabled == true }
}

// From Material Icons by Google, under the Apache License 2.0.
private val playIcon = pathIcon("play", "M8,5v14l11,-7z")
private val pauseIcon = pathIcon("pause", "M6,19h4V5H6v14zM14,5v14h4V5h-4z")
private val soundIcon = pathIcon("sound", "M3,9v6h4l5,5V4L7,9H3zM16.5,12c0,-1.77 -1.02,-3.29 -2.5,-4.03v8.05c1.48,-0.73 2.5,-2.25 2.5,-4.02zM14,3.23v2.06c2.89,0.86 5,3.54 5,6.71s-2.11,5.85 -5,6.71v2.06c4.01,-0.91 7,-4.49 7,-8.77s-2.99,-7.86 -7,-8.77z")
private val mutedIcon = pathIcon("muted", "M16.5,12c0,-1.77 -1.02,-3.29 -2.5,-4.03v2.21l2.45,2.45c0.03,-0.2 0.05,-0.41 0.05,-0.63zM19,12c0,0.94 -0.2,1.82 -0.54,2.64l1.51,1.51C20.63,14.91 21,13.5 21,12c0,-4.28 -2.99,-7.86 -7,-8.77v2.06c2.89,0.86 5,3.54 5,6.71zM4.27,3L3,4.27 7.73,9H3v6h4l5,5v-6.73l4.25,4.25c-0.67,0.52 -1.42,0.93 -2.25,1.18v2.06c1.38,-0.31 2.63,-0.95 3.69,-1.81L19.73,21 21,19.73l-9,-9L4.27,3zM12,4L9.91,6.09 12,8.18V4z")
private val largeIcon = pathIcon("large", "M7,14H5v5h5v-2H7v-3zM5,10h2V7h3V5H5v5zM17,17h-3v2h5v-5h-2v3zM14,5v2h3v3h2V5h-5z")
private val smallIcon = pathIcon("small", "M5,16h3v3h2v-5H5v2zM8,8H5v2h5V5H8v3zM14,19h2v-3h3v-2h-5v5zM16,8V5h-2v5h5V8h-3z")
private val noVideo = pathIcon("no-video", "M21,6.5l-4,4V7c0,-0.55 -0.45,-1 -1,-1H9.82L21,17.18V6.5zM3.27,2L2,3.27 4.73,6H4c-0.55,0 -1,0.45 -1,1v10c0,0.55 0.45,1 1,1h12c0.21,0 0.39,-0.08 0.54,-0.18L19.73,21 21,19.73 3.27,2z")
