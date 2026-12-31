import 'package:flutter/services.dart';

import '../core/phone.dart';
import 'registry.dart';

/// The keyboard that suits what a text field is for, and what the system can fill in.
class TextHints {
  TextHints(this._node, {required this.isArea});
  final Node _node;
  final bool isArea;

  String? get kind => isArea ? null : _node.string('kind');

  /// Not a name or address of some kind, which would be spoiled by corrections.
  bool get _isProse =>
      !const {'email', 'number', 'password', 'code', 'url', 'username', 'phone'}.contains(kind);

  TextInputType get keyboard => switch (kind) {
    'email' => TextInputType.emailAddress,
    'number' => const TextInputType.numberWithOptions(decimal: true),
    'code' => TextInputType.number,
    'url' => TextInputType.url,
    'phone' => TextInputType.phone,
    _ => isArea ? TextInputType.multiline : TextInputType.text,
  };

  List<String>? get autofill => switch (kind) {
    'email' => const [AutofillHints.email],
    'code' => const [AutofillHints.oneTimeCode],
    'url' => const [AutofillHints.url],
    'username' => const [AutofillHints.username],
    'phone' => const [AutofillHints.telephoneNumber],
    _ => null,
  };

  TextCapitalization get capitalization =>
      TextCapitalization.values.asNameMap()[_node.string('autocapitalize')] ??
      (_isProse ? TextCapitalization.sentences : TextCapitalization.none);

  bool get autocorrect => switch (_node.string('autocorrect')) {
    'on' => true,
    'off' => false,
    _ => _isProse,
  };

  List<TextInputFormatter> get formatters => [
    if (kind == 'phone')
      TextInputFormatter.withFunction((old, value) {
        if (value.isComposingRangeValid) return value;
        final cursor = value.selection.isValid ? value.selection.start : value.text.length;
        final isForward = value.text.length < old.text.length && cursor == old.selection.start;
        final phone = formatPhone(value.text, cursor, _node.string('country'), skips: isForward);
        return TextEditingValue(
          text: phone.text,
          selection: TextSelection.collapsed(offset: phone.cursor),
        );
      })
    else if (_node.integer('max-length') case final limit?)
      TextInputFormatter.withFunction((old, value) {
        final text = limited(value.text, limit: limit, old: old.text);
        if (text == value.text) return value;
        if (text == old.text) return old;
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }),
  ];
}

/// [text] if it may replace [old] in a field with a maximum length, or else what may. Counts as
/// JavaScript's `length` does. What the server sent may be longer, and can still be made shorter.
String limited(String text, {required int limit, required String old}) {
  if (text.length <= limit || text.length <= old.length) return text;
  if (old.length >= limit) return old;
  // Not half of an emoji.
  final isSplit = limit > 0 && (text.codeUnitAt(limit - 1) & 0xFC00) == 0xD800;
  return text.substring(0, isSplit ? limit - 1 : limit);
}
