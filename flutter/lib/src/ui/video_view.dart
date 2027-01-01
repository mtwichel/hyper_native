import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide Element;
import 'package:video_player/video_player.dart';

import '../core/control.dart';
import '../core/hyper_app.dart';
import '../core/playback.dart';
import '../core/words.dart';
import 'image_view.dart';
import 'registry.dart';

class VideoView extends StatelessWidget {
  const VideoView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final url = node.url('src');
    // Another address is another video.
    return _Video(node, url, key: ValueKey(url));
  }
}

class _Video extends StatefulWidget {
  const _Video(this.node, this.url, {super.key});
  final Node node;
  final Uri? url;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> with AutomaticKeepAliveClientMixin {
  VideoPlayerController? _controller;
  Playback? _playback;
  HyperApp? _app;
  ScrollPosition? _scroll;
  bool _hasFailed = false;
  bool _hasStarted = false;
  bool _isFullScreen = false;
  bool _isLookingSoon = false;

  Node get node => widget.node;
  bool get _isAutomatic => node.boolean('autoplay');

  /// A list drops what is out of view, and with it how far the video was.
  @override
  bool get wantKeepAlive => _controller != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = HyperScope.of(context).app;
    if (app != _app) {
      _app?.removeListener(_lookSoon);
      _app = app..addListener(_lookSoon);
    }
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_lookSoon);
      _scroll = scroll?..addListener(_lookSoon);
    }
    if (_playback == null) {
      _playback = Playback(isAutomatic: _isAutomatic, movesLess: MediaQuery.disableAnimationsOf(context));
      // With a poster nothing is loaded until it plays.
      if (node.string('poster') == null) _load();
    }
    _lookSoon();
  }

  @override
  void didUpdateWidget(_Video old) {
    super.didUpdateWidget(old);
    unawaited(_controller?.setLooping(node.boolean('loop')));
    _lookSoon();
  }

  @override
  void dispose() {
    _app?.removeListener(_lookSoon);
    _scroll?.removeListener(_lookSoon);
    unawaited(_controller?.dispose());
    super.dispose();
  }

  VideoPlayerController? _load() {
    final url = widget.url;
    if (url == null || _controller != null) return _controller;
    final controller = _controller = VideoPlayerController.networkUrl(
      url,
      // One without sound goes along with the user's music.
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: _isAutomatic),
    )..addListener(_changed);
    updateKeepAlive();
    unawaited(_prepare(controller));
    return controller;
  }

  Future<void> _prepare(VideoPlayerController controller) async {
    try {
      if (_isAutomatic) await controller.setVolume(0);
      await controller.setLooping(node.boolean('loop'));
      await controller.initialize();
    } on Object {
      // Also where there is no player, such as on Windows and Linux.
      if (mounted) setState(() => _hasFailed = true);
    }
  }

  void _changed() {
    final value = _controller!.value;
    final hasStarted = _hasStarted || (value.isInitialized && value.isPlaying);
    if (hasStarted == _hasStarted && value.hasError == _hasFailed) return;
    setState(() {
      _hasStarted = hasStarted;
      _hasFailed = _hasFailed || value.hasError;
    });
  }

  void _play() {
    final controller = _load();
    if (controller != null) unawaited(controller.play());
    setState(() {});
  }

  /// After the frame, since only then is it where it will be.
  void _lookSoon() {
    if (_isLookingSoon) return;
    _isLookingSoon = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _isLookingSoon = false;
        if (mounted) _follow();
      })
      ..ensureVisualUpdate();
  }

  void _follow() {
    final isVisible = _app?.visibleScreen == node.screen && (_isFullScreen || _isInView);
    switch (_playback!.follow(isVisible: isVisible, isPlaying: _controller?.value.isPlaying ?? false)) {
      case PlaybackAction.play:
        _play();
      case PlaybackAction.pause:
        unawaited(_controller?.pause());
      case null:
    }
  }

  /// Whether at least a fifth of it is.
  bool get _isInView {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    // One that a list keeps, but doesn't show.
    for (RenderObject child = box; child.parent != null; child = child.parent!) {
      final data = child.parentData;
      if (data is KeepAliveParentDataMixin && data.keptAlive) return false;
    }
    final viewport = _scroll?.context.notificationContext?.findRenderObject();
    if (viewport is! RenderBox) return true;
    final shown = (box.localToGlobal(Offset.zero, ancestor: viewport) & box.size).intersect(
      Offset.zero & viewport.size,
    );
    return shown.width > 0 &&
        shown.height > 0 &&
        shown.width * shown.height >= box.size.width * box.size.height * 0.2;
  }

  Future<void> _openFullScreen() async {
    final controller = _controller;
    if (controller == null) return;
    setState(() => _isFullScreen = true);
    await showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Semantics(
          label: node.string('label'),
          container: true,
          explicitChildNodes: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Picture(controller, fit: BoxFit.contain),
              SafeArea(
                child: _Controls(
                  controller,
                  node.words,
                  isFullScreen: true,
                  onFullScreen: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _isFullScreen = false);
    _lookSoon();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final ratio = node.number('ratio') ?? 0;
    final fit = node.string('fit') == 'cover' ? BoxFit.cover : BoxFit.contain;
    // One that already does something leaves the taps to that.
    final hasControls = node.string('controls') != 'none' && !node.element.isTappable;
    final poster = node.url('poster');
    final controller = _controller;
    final hasFailed = _hasFailed || widget.url == null;
    return Semantics(
      label: node.string('label'),
      container: node.string('label') != null,
      // Or the button would have both names.
      explicitChildNodes: hasControls,
      child: AspectRatio(
        aspectRatio: ratio > 0 ? ratio : 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(node.string('shape') == 'rounded' ? 12 : 0),
          child: ColoredBox(
            color: hasFailed || (!_hasStarted && poster == null) ? scheme.surfaceContainerHigh : Colors.black,
            child: hasFailed
                ? Icon(Icons.videocam_off_outlined, color: scheme.onSurfaceVariant)
                : _isFullScreen
                // The picture is there meanwhile.
                ? null
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      if (controller != null) _Picture(controller, fit: fit),
                      if (poster != null && !_hasStarted)
                        RemoteImage(
                          poster,
                          fit: fit,
                          placeholder: (context, {required hasFailed}) =>
                              ColoredBox(color: scheme.surfaceContainerHigh),
                        ),
                      if (hasControls)
                        if (controller != null && _hasStarted)
                          _Controls(
                            controller,
                            node.words,
                            isFullScreen: false,
                            onFullScreen: () => unawaited(_openFullScreen()),
                          )
                        else
                          _PlayButton(
                            node.words.play,
                            isBusy: controller?.value.isPlaying ?? false,
                            onPlay: _play,
                          ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.controller, {required this.fit});
  final VideoPlayerController controller;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, child) => !value.isInitialized || value.size.isEmpty
        ? const SizedBox.expand()
        : FittedBox(
            fit: fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox.fromSize(size: value.size, child: child),
          ),
    child: VideoPlayer(controller),
  );
}

class _PlayButton extends StatelessWidget {
  const _PlayButton(this.label, {required this.isBusy, required this.onPlay});
  final String label;
  final bool isBusy;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onPlay,
        child: Center(
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
            child: isBusy
                ? const SizedBox.square(dimension: 32, child: CircularProgressIndicator(color: Colors.white))
                : const Icon(Icons.play_arrow, size: 36, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

/// What the plugin leaves to the app. They disappear while the video plays, and a tap brings them back.
class _Controls extends StatefulWidget {
  const _Controls(this.controller, this.words, {required this.isFullScreen, required this.onFullScreen});
  final VideoPlayerController controller;
  final HyperWords words;
  final bool isFullScreen;
  final VoidCallback onFullScreen;

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  Timer? _timer;
  bool _isShown = true;
  double? _dragged;
  bool _wasPlaying = false;
  VideoPlayerController get _controller => widget.controller;
  HyperWords get _words => widget.words;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }

  void _changed() {
    final isPlaying = _controller.value.isPlaying;
    if (isPlaying == _wasPlaying) return;
    _wasPlaying = isPlaying;
    _show();
  }

  void _show() {
    if (!_isShown) setState(() => _isShown = true);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () {
      // Nothing may disappear by itself while a screen reader is on.
      if (!mounted ||
          !_controller.value.isPlaying ||
          _dragged != null ||
          MediaQuery.accessibleNavigationOf(context)) {
        return;
      }
      setState(() => _isShown = false);
    });
  }

  void _toggle(VideoPlayerValue value) {
    unawaited(value.isPlaying ? _controller.pause() : _controller.play());
    _show();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _controller,
    builder: (context, value, _) {
      final length = value.duration.inMilliseconds;
      final position =
          _dragged ?? (length == 0 ? 0.0 : (value.position.inMilliseconds / length).clamp(0.0, 1.0));
      return Material(
        type: MaterialType.transparency,
        child: IconButtonTheme(
          data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Colors.white)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                label: _isShown ? _words.hideControls : _words.showControls,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _isShown && value.isPlaying ? setState(() => _isShown = false) : _show(),
                ),
              ),
              if (value.isPlaying && value.isBuffering)
                const Center(child: CircularProgressIndicator(color: Colors.white)),
              if (_isShown)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xC0000000)],
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => _toggle(value),
                          tooltip: value.isPlaying ? _words.pause : _words.play,
                          icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                        ),
                        Expanded(
                          child: Slider(
                            value: position,
                            activeColor: Colors.white,
                            inactiveColor: Colors.white38,
                            semanticFormatterCallback: (position) => clock(value.duration * position),
                            onChanged: length == 0 ? null : (position) => setState(() => _dragged = position),
                            onChangeEnd: (position) async {
                              await _controller.seekTo(value.duration * position);
                              if (!mounted) return;
                              setState(() => _dragged = null);
                              _show();
                            },
                          ),
                        ),
                        Text(
                          '${clock(value.duration * position)} / ${clock(value.duration)}',
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white),
                        ),
                        IconButton(
                          onPressed: () {
                            unawaited(_controller.setVolume(value.volume == 0 ? 1 : 0));
                            _show();
                          },
                          tooltip: value.volume == 0 ? _words.soundOn : _words.soundOff,
                          icon: Icon(value.volume == 0 ? Icons.volume_off : Icons.volume_up),
                        ),
                        IconButton(
                          onPressed: widget.onFullScreen,
                          tooltip: widget.isFullScreen ? _words.leaveFullScreen : _words.fullScreen,
                          icon: Icon(widget.isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
