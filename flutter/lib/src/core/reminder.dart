import 'element.dart';

/// Something that the device tells the user later, without the server.
class Reminder {
  const Reminder({required this.id, required this.at, required this.title, this.message, this.link});

  final String id;
  final DateTime at;
  final String title;
  final String? message;

  /// What a tap opens.
  final String? link;

  /// From a control with `remind`. Null if something is missing, or the time has passed.
  static Reminder? parse(Element element, Uri base, DateTime now) {
    final (id, title, at) = (
      element['remind'] ?? '',
      element['remind-title'] ?? '',
      element['remind-at'] ?? '',
    );
    // Without an offset, it would be on the clock of this device.
    final instant = _offset.hasMatch(at) ? DateTime.tryParse(at) : null;
    if (id.isEmpty || title.isEmpty || instant == null || !instant.isAfter(now)) return null;
    final link = Uri.tryParse(element['remind-open'] ?? '');
    return Reminder(
      id: id,
      at: instant,
      title: title,
      message: element['remind-message'],
      link: link == null || element['remind-open'] == null ? null : '${base.resolveUri(link)}',
    );
  }

  static final _offset = RegExp(r'T.*(Z|[+-]\d\d:\d\d)$');
}

/// Unavailable if the app was built without it, or the reminder makes no sense.
enum ReminderPermission { granted, denied, unavailable }

/// Where the reminders are kept, which is the system. Tests replace it.
abstract interface class ReminderCenter {
  /// Asks the user, unless they have decided already.
  Future<ReminderPermission> allow();

  /// Takes the place of one with the same id.
  Future<void> set(Reminder reminder);
  Future<void> remove(String id);
  Future<void> removeAll();
}
