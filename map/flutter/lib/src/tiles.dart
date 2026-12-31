/// Where the pictures of the map come from.
class MapTiles {
  const MapTiles({required this.url, required this.attribution, this.maxZoom = 19});

  /// Such as `https://tiles.example.com/{z}/{x}/{y}{r}.png?key=…`. `{r}` becomes `@2x` on a sharp screen.
  final String url;

  /// Who made the map, and the address that the name leads to. It is always shown: every service asks for it.
  final Map<String, String> attribution;

  /// The closest that the service has pictures for.
  final int maxZoom;
}
