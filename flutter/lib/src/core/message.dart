import 'element.dart';
import 'transport.dart';

enum MessageTone { accent, secondary, success, warning, danger }

/// Something to tell the user briefly, over whatever is on screen.
class Message {
  Message(this.text, {this.tone, this.action});

  final String text;
  final MessageTone? tone;

  /// For what a browser lets only the user do.
  final ({String label, void Function() run})? action;

  /// Reads `Nav-Message`: maybe a tone, and then percent-encoded text.
  static Message? parse(String? header) {
    final all = (header ?? '').trim();
    final space = all.indexOf(' ');
    final tone = space < 0 ? null : MessageTone.values.asNameMap()[all.substring(0, space)];
    final text = tone == null ? all : all.substring(space).trim();
    if (text.isEmpty) return null;
    try {
      return Message(Uri.decodeComponent(text), tone: tone);
    } on Object {
      // Not encoded, and still better than nothing.
      return Message(text, tone: tone);
    }
  }
}

extension Questions on Element {
  /// What to ask before a control runs. Without a word for the button it is the client's own.
  ({String title, String? message, String? button})? get question {
    final text = this['confirm'] ?? this['confirm-title'];
    if (text == null) return null;
    final title = this['confirm-title'] ?? '';
    return (
      title: title.isEmpty ? text : title,
      message: title.isEmpty ? null : this['confirm'],
      button: this['confirm-label'] ?? this['label'],
    );
  }
}

extension Navigates on Response {
  /// Whether a response without markup still says what should happen.
  bool get navigates => const ['nav-close', 'nav-tab', 'nav-open', 'nav-message'].any(headers.containsKey);
}
