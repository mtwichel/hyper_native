import 'dart:convert';

import 'element.dart';

/// The colors in a `<theme>`, by name. Whatever it leaves out stays as the app has it.
class ServerTheme {
  const ServerTheme([this.colors = const {}]);

  /// Leaves out a color that can't be read, so that one mistake doesn't cost the others.
  factory ServerTheme.of(Element root) => ServerTheme({
    for (final element in root.children)
      if (element.tag == 'color')
        if ((element['name'], _parse(element['value']), _parse(element['dark'] ?? element['value'])) case (
          final name?,
          final light?,
          final dark?,
        ))
          name: (light: light, dark: dark),
  });

  /// As `0xAARRGGBB`, and opaque.
  final Map<String, ({int light, int dark})> colors;

  static final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

  static int? _parse(String? text) =>
      text != null && _hex.hasMatch(text) ? 0xFF000000 + int.parse(text.substring(1), radix: 16) : null;
}

/// The last `<theme>` from the server, which the app opens with the next time.
class SavedTheme {
  const SavedTheme(this.url, this.etag, this.markup);

  final Uri url;
  final String? etag;
  final List<int> markup;

  /// One that can't be read is as good as none.
  static SavedTheme? decode(List<int> data) {
    try {
      if (jsonDecode(utf8.decode(data)) case {
        'url': final String url,
        'etag': final String? etag,
        'markup': final String markup,
      }) {
        return SavedTheme(Uri.parse(url), etag, utf8.encode(markup));
      }
    } on FormatException {
      // As below.
    }
    return null;
  }

  List<int> encode() => utf8.encode(
    jsonEncode({'url': '$url', 'etag': etag, 'markup': utf8.decode(markup, allowMalformed: true)}),
  );
}
