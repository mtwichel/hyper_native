import 'dart:convert';

import 'package:xml/xml.dart';

/// One tag from the server.
class Element {
  Element._(this.tag, this.attributes, this.children, this.text, this.uid);

  /// Throws a [ProtocolException] if [data] is not one XML element.
  factory Element.parse(List<int> data) {
    try {
      return Element._from(XmlDocument.parse(utf8.decode(data)).rootElement);
    } on XmlException catch (error) {
      throw ProtocolException('$error');
    } on FormatException catch (error) {
      throw ProtocolException('$error');
    } on StateError {
      throw ProtocolException('The document is empty.');
    }
  }

  factory Element._from(XmlElement xml) => Element._(
    xml.name.qualified,
    {for (final attribute in xml.attributes) attribute.name.qualified: attribute.value},
    [for (final child in xml.childElements) Element._from(child)],
    [
      for (final child in xml.children)
        if (child is XmlText || child is XmlCDATA) child.value ?? '',
    ].join().trim(),
    ++_lastUid,
  );

  static int _lastUid = 0;

  final String tag;
  final Map<String, String> attributes;
  final List<Element> children;
  final String text;

  /// Different for every element ever parsed, so state kept under it (a draft, a running
  /// request) goes away when the server replaces the element.
  final int uid;

  String? operator [](String name) => attributes[name];
  String? get id => attributes['id'];

  Element copyWith({Map<String, String>? attributes, List<Element>? children, String? text}) =>
      Element._(tag, attributes ?? this.attributes, children ?? this.children, text ?? this.text, uid);

  /// The first match, from this element down.
  Element? first(bool Function(Element) matches) {
    if (matches(this)) return this;
    for (final child in children) {
      if (child.first(matches) case final found?) return found;
    }
    return null;
  }
}

/// The server broke the protocol.
class ProtocolException implements Exception {
  ProtocolException(this.message);
  final String message;

  @override
  String toString() => message;
}
