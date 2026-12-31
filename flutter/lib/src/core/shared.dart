import 'element.dart';
import 'links.dart';

/// What a control gives to the system's share sheet.
class Shared {
  Shared(Element element, Uri base)
    : text = element['share'],
      url = switch (element['share-url']) {
        final address? => Schemes().resolve(address, base)?.toString(),
        _ => null,
      },
      subject = element['share-subject'];

  final String? text;
  final String? url;

  /// For apps that have one, such as mail.
  final String? subject;

  /// All of it but the subject, where an address has no place of its own.
  String get fullText => [?text, ?url].join('\n');
}
