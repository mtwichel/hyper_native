import 'element.dart';

/// Whether a tap on its header opens and closes a section. It needs one for that.
bool isCollapsible(Element element) =>
    element.tag == 'section' && element['collapsible'] == 'true' && (element['header'] ?? '').isNotEmpty;

/// Which collapsible sections of a screen are open. A section that comes back with the same `id` or header is the same one.
class OpenSections {
  final Map<String, ({bool isOpen, String errors})> _states = {};

  bool isOpen(Element section) {
    if (!isCollapsible(section)) return true;
    final key = _keyOf(section);
    final errors = _errorsIn(section);
    final state = _states[key];
    // An error that is new has to be seen. The section then stays open once it is gone.
    if (errors.isNotEmpty && errors != state?.errors) {
      _states[key] = (isOpen: true, errors: errors);
    } else if (state != null) {
      _states[key] = (isOpen: state.isOpen, errors: errors);
    }
    return _states[key]?.isOpen ?? section['expanded'] == 'true';
  }

  void toggle(Element section) =>
      _states[_keyOf(section)] = (isOpen: !isOpen(section), errors: _errorsIn(section));
}

String _keyOf(Element section) => switch (section.id) {
  final id? when id.isNotEmpty => '#$id',
  _ => section['header']!,
};

/// Different for every error the server sends.
String _errorsIn(Element element) {
  final error = element['error'] ?? '';
  return '${error.isEmpty ? '' : '${element.uid}:$error;'}${element.children.map(_errorsIn).join()}';
}
