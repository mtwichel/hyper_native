import 'control.dart';
import 'element.dart';
import 'timers.dart';

/// What the device says when a control asks where the user is.
sealed class Location {
  const Location();

  /// For `Hyper-Location`. If not [isPrecise], to two decimals, which is about a kilometer.
  String header({required bool isPrecise});
}

class GrantedLocation extends Location {
  const GrantedLocation(this.latitude, this.longitude, this.accuracy);
  final double latitude;
  final double longitude;

  /// How far from there the user may be, in meters.
  final double accuracy;

  @override
  String header({required bool isPrecise}) {
    String degrees(double value) => value.toStringAsFixed(isPrecise ? 6 : 2);
    // What rounding adds.
    final meters = (accuracy < 0 ? 0 : accuracy) + (isPrecise ? 0 : 800);
    return 'granted; latitude=${degrees(latitude)}; longitude=${degrees(longitude)}; '
        'accuracy=${meters.toStringAsFixed(0)}';
  }
}

class NoLocation extends Location {
  const NoLocation.denied() : _why = 'denied';

  /// The device can't tell, or the app was built without it.
  const NoLocation.unavailable() : _why = 'unavailable';
  final String _why;

  @override
  String header({required bool isPrecise}) => _why;
}

extension AsksForLocation on Element {
  bool get asksForPreciseLocation => this['ask'] == 'precise-location';
  bool get asksForLocation => this['ask'] == 'location' || asksForPreciseLocation;

  /// Whether only the user runs it, and never the app by itself.
  bool get isRunByHand =>
      delay == null &&
      switch (trigger) {
        null || TapTrigger() || ChangeTrigger() => true,
        _ => false,
      };
}
