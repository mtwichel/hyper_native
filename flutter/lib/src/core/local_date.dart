/// What a `date-field` asks for. Its values are as on a wall clock, with no time zone:
/// `2027-01-10`, `18:00` or `2027-01-10T18:00`.
enum DateKind {
  date,
  time,
  datetime;

  static DateKind of(String? name) => values.asNameMap()[name] ?? date;

  bool get hasDate => this != time;
  bool get hasTime => this != date;

  /// In UTC, where every hour exists. A time is on the first day of 1970. Null if it is something else.
  DateTime? parse(String? text) {
    final whole = switch (this) {
      date => '${text}T00:00',
      time => '1970-01-01T$text',
      datetime => '$text',
    };
    final match = RegExp(r'^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(:\d\d(\.\d+)?)?$').firstMatch(whole);
    if (match == null) return null;
    final [year, month, day, hour, minute] = [for (var i = 1; i <= 5; i++) int.parse(match[i]!)];
    final value = DateTime.utc(year, month, day, hour, minute);
    // Such as the 30th of February.
    return value.month == month && value.day == day && value.hour == hour && value.minute == minute
        ? value
        : null;
  }

  String format(DateTime value) {
    final text = DateTime.utc(value.year, value.month, value.day, value.hour, value.minute).toIso8601String();
    return switch (this) {
      date => text.substring(0, 10),
      time => text.substring(11, 16),
      datetime => text.substring(0, 16),
    };
  }

  /// The closest value from [min] to [max].
  DateTime clamp(DateTime value, String? min, String? max) {
    final (low, high) = (parse(min), parse(max));
    final capped = high != null && value.isAfter(high) ? high : value;
    return low != null && capped.isBefore(low) ? low : capped;
  }
}
