import 'package:flutter_map/flutter_map.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart' hide Element;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'pin.dart';
import 'tiles.dart';

extension AddMap on Registry {
  /// Draws `<map>` and the `<pin>`s in it with flutter_map.
  void addMap(MapTiles tiles) =>
      component('map', (context, node) => MapView(node: node, tiles: tiles), handlesTaps: true);
}

/// Close enough to find one place, with its streets around it.
const _closest = 15.0;

/// Services want to know which app asks.
final Future<String> _userAgent = PackageInfo.fromPlatform().then(
  (info) => '${info.packageName}/${info.version}',
  onError: (_) => 'hyper_native_map',
);

class MapView extends StatefulWidget {
  const MapView({super.key, required this.node, required this.tiles});
  final Node node;
  final MapTiles tiles;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  final _controller = MapController();

  /// Whether the camera is where the pins are. After that, it is the user's.
  bool _hasFitted = false;

  @override
  void initState() {
    super.initState();
    _hasFitted = pinsOf(widget.node).isNotEmpty;
  }

  @override
  void didUpdateWidget(MapView old) {
    super.didUpdateWidget(old);
    final pins = pinsOf(widget.node);
    if (_hasFitted || pins.isEmpty) return;
    _hasFitted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.fitCamera(_fit(pins));
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// With room above, since a pin stands on its place.
  static CameraFit _fit(List<Pin> pins) => CameraFit.coordinates(
    coordinates: [for (final pin in pins) pin.place],
    padding: const EdgeInsets.fromLTRB(32, 56, 32, 32),
    maxZoom: _closest,
  );

  @override
  Widget build(BuildContext context) {
    final MapView(:node, :tiles) = widget;
    final pins = pinsOf(node);
    final ratio = node.number('ratio') ?? 0;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: node.string('label') ?? node.words.map,
      child: AspectRatio(
        aspectRatio: ratio > 0 ? ratio : 1.5,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: const LatLng(0, 0),
              initialZoom: 1,
              initialCameraFit: pins.isEmpty ? null : _fit(pins),
              maxZoom: tiles.maxZoom.toDouble(),
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              // A list may drop what is out of view, and the camera with it.
              keepAlive: true,
            ),
            children: [
              FutureBuilder(
                future: _userAgent,
                builder: (context, agent) => !agent.hasData
                    ? const SizedBox.shrink()
                    : TileLayer(
                        urlTemplate: tiles.url,
                        maxNativeZoom: tiles.maxZoom,
                        retinaMode: tiles.url.contains('{r}') && RetinaMode.isHighDensity(context),
                        tileProvider: NetworkTileProvider(headers: {'User-Agent': agent.data!}),
                      ),
              ),
              MarkerLayer(
                // The selected one is above the others.
                markers: [
                  for (final pin in [
                    ...pins.where((pin) => !pin.isSelected),
                    ...pins.where((pin) => pin.isSelected),
                  ])
                    Marker(
                      key: ValueKey(pin.key),
                      point: pin.place,
                      width: pin.isSelected ? 180 : 48,
                      height: pin.isSelected ? 80 : 48,
                      alignment: Alignment.topCenter,
                      child: _PinView(pin),
                    ),
                ],
              ),
              Align(alignment: AlignmentDirectional.bottomEnd, child: _Attribution(tiles.attribution)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PinView extends StatelessWidget {
  const _PinView(this.pin);
  final Pin pin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canTap = pin.node.isTappable;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (pin.isSelected)
          ExcludeSemantics(
            child: Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                child: Text(
                  pin.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ),
          ),
        Semantics(
          container: true,
          button: canTap,
          selected: pin.isSelected,
          label: pin.title,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canTap ? pin.node.perform : null,
            child: SizedBox.square(
              dimension: 48,
              child: OverflowBox(
                maxHeight: 60,
                maxWidth: 60,
                alignment: Alignment.bottomCenter,
                // The point of the drawing is a twelfth above its edge.
                child: Transform.translate(
                  offset: Offset(0, pin.isSelected ? 4 : 3),
                  child: Icon(
                    Icons.location_on,
                    size: pin.isSelected ? 48 : 36,
                    color: scheme.primary,
                    shadows: [Shadow(color: scheme.surface, blurRadius: 3)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution(this.names);
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Wrap(
        spacing: 6,
        children: [
          for (final MapEntry(key: name, value: address) in names.entries)
            Semantics(
              link: true,
              child: GestureDetector(
                onTap: () => launchUrl(Uri.parse(address), mode: LaunchMode.externalApplication),
                child: Text(name, style: Theme.of(context).textTheme.labelSmall),
              ),
            ),
        ],
      ),
    ),
  );
}
