import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' hide Element;

import '../core/hyper_app.dart';

/// What the app around a `HyperView` can ask of it. Make one, keep it, and give it to the view.
///
/// It works from the start: a link that arrives before the view does is opened as soon as it can be.
class HyperController with WidgetsBindingObserver {
  HyperApp? _app;
  String? _link;

  /// The one that the system started the app with.
  String? _launchLink;

  /// Opens the screen at a link or path from outside the app, such as a universal link or a
  /// notification. Someone who has to sign in first gets it after that. Links to other servers are ignored.
  void open(String link) {
    final app = _app;
    app == null ? _link = link : unawaited(app.openLink(link));
  }

  /// Opens the links that the system gives the app. Call it before `runApp`, or Flutter's own
  /// navigator gets them first. A browser needs none of this.
  void listenForLinks() {
    if (kIsWeb) return;
    final route = WidgetsFlutterBinding.ensureInitialized().platformDispatcher.defaultRouteName;
    if (route != '/') _launchLink = route;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    open('${routeInformation.uri}');
    return true;
  }

  /// Call it when the push service has a new token. The app then asks the `push` function for it.
  void pushTokenChanged() => _app?.refreshPush();

  /// Someone who returns to where they were has already seen the link that first started the app.
  void attach(HyperApp app, {required bool isRestored}) {
    _app = app;
    final link = _link ?? (isRestored ? null : _launchLink);
    _link = _launchLink = null;
    if (link != null) open(link);
  }

  void detach(HyperApp app) {
    if (_app == app) _app = null;
  }
}
