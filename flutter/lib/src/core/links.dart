/// Which addresses may leave the app. `http` and `https` always, and others when the app lists them.
class Schemes {
  Schemes([Set<String> names = const {}])
    : _allowed = {
        'http',
        'https',
        for (final name in names) name.toLowerCase().replaceAll(RegExp('[^a-z0-9+.-]'), ''),
      }.difference(_never);

  /// These run code or read files, so no setting can allow them.
  static const _never = {'javascript', 'data', 'vbscript', 'blob', 'file'};
  final Set<String> _allowed;

  /// The address, or null if it may not be opened.
  Uri? resolve(String address, Uri base) {
    try {
      // A browser would ignore these, so they must not hide a scheme from this check.
      final url = base.resolve(address.trim().replaceAll(RegExp(r'[\t\r\n]'), ''));
      return _allowed.contains(url.scheme.toLowerCase()) ? url : null;
    } on FormatException {
      return null;
    }
  }
}
