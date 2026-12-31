/// What a [HyperEvent] is about.
enum HyperEventKind {
  /// A screen shows, also from a copy or by going back.
  screen,

  /// The user has used a control.
  control,

  /// A request got an error, nothing at all, or something that the client can't use.
  failure,
}

/// Something that happened in the client, for the app's own analytics or crash reports.
class HyperEvent {
  HyperEvent(this.kind, Uri url, {this.method, this.status, this.id}) : url = _withoutQuery(url);

  final HyperEventKind kind;

  /// Of the screen or the request, without its query, which can hold what the user has entered.
  final Uri url;

  /// Of the request that a control sends, or that failed.
  final String? method;

  /// Of the answer that a screen shows, unless that is a copy, or of the one that failed.
  final int? status;

  /// The control's own `id`.
  final String? id;

  static Uri _withoutQuery(Uri url) => Uri.parse('$url'.split(RegExp('[?#]')).first);

  @override
  String toString() => [kind.name, ?method, url, ?status, ?id].join(' ');
}
