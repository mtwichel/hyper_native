import 'package:flutter/foundation.dart';

import 'element.dart';
import 'guesses.dart';
import 'files.dart';
import 'open_sections.dart';
import 'timers.dart';

/// Where a screen's content came from.
class ScreenOrigin {
  ScreenOrigin({this.groups = const {}, DateTime? madeAt, this.etag, this.isCopy = false, this.status})
    : madeAt = madeAt ?? DateTime(0);

  /// The cache groups the server put the screen in.
  final Set<String> groups;
  final DateTime madeAt;
  final String? etag;

  /// Whether it is a copy that the server has not confirmed.
  final bool isCopy;

  /// Of the answer, unless it is a copy.
  final int? status;
}

enum Phase { idle, loading, loaded, failed }

/// One live screen: what the server sent, and what the user has done to it since.
class Screen extends ChangeNotifier {
  Screen(this.url, {this.loadingTitle});

  /// The last URL in the chain, when the server redirected.
  Uri url;
  Phase phase = Phase.idle;

  /// Why loading failed.
  String? failure;
  Element? content;

  /// Shown until the server's own title arrives.
  String? loadingTitle;

  ScreenOrigin origin = ScreenOrigin();

  /// Whether the content is still just as the server sent it.
  bool isUntouched = true;
  bool isStale = false;

  /// When the content was made, if the server can't be reached for anything newer.
  DateTime? outdatedSince;

  /// Which sections the user has opened and closed.
  final OpenSections sections = OpenSections();

  /// What the user entered, by the input's `uid`.
  Map<int, String> drafts = {};

  /// The files the user chose, by the input's `uid`. Its draft is the file's name.
  Map<int, PickedFile> files = {};

  /// Images that are being made smaller, by field key. False once one turns out to be too large.
  final Map<String, Future<bool>> shrinking = {};

  /// How much of them has been sent, from 0 to 1, by the input's `uid`.
  final Map<int, double> progress = {};

  /// Input from before the app was restored, by field key, until the inputs arrive.
  Map<String, String> restoredInput = {};

  /// What the inputs held when the screen loaded, by field key.
  Map<String, String> loadedInput = {};

  /// Inputs that the user has changed since the form was last saved, by field key.
  Set<String> edited = {};

  /// What a form held when it was last sent with success since the screen loaded, by field key.
  Map<String, String> savedInput = {};

  /// What to do once the user agrees to lose that, and the button that says so.
  ({int uid, VoidCallback go})? leaving;

  /// Controls with a request running, by `uid`.
  final Set<int> busy = {};

  /// What controls with `select` show until they are answered.
  final guesses = Guesses();

  /// Elements whose `appear` has already fired, by `uid`.
  final Set<int> appeared = {};

  /// Elements that do something when their time is up, by `uid`.
  final timers = ScreenTimers();
  int latestLoad = 0;

  /// Whether it was opened by its address, and so may stand in for a sheet.
  bool isLinked = false;

  /// A control waiting for the user to answer its `confirm` question.
  Element? confirming;
  String? errorMessage;

  String get title => content?['title'] ?? loadingTitle ?? '';

  /// Changes something the user can see.
  void update(VoidCallback change) {
    change();
    notifyListeners();
  }
}

enum LayerStyle { base, sheet, cover }

/// A navigation stack, and the sheet on top of it, which is another layer.
class Layer {
  Layer(this.root, {this.style = LayerStyle.base, this.parent});

  final Screen root;
  final LayerStyle style;
  final Layer? parent;
  List<Screen> path = const [];
  Layer? presented;

  List<Screen> get screens => [root, ...path];
  Layer get top => presented?.top ?? this;
  Screen get visibleScreen => path.lastOrNull ?? root;

  /// This layer and every sheet above it.
  List<Layer> get stack => [this, ...?presented?.stack];
}

class AppTab {
  AppTab(this.id, this.url, this.element, this.layer);

  final String id;

  /// Where the server said it starts.
  final Uri url;
  Element element;
  final Layer layer;
}
