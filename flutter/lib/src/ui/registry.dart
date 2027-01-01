import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import '../core/files.dart';
import '../core/hyper_app.dart';
import '../core/navigation.dart';
import '../core/options.dart';
import '../core/slot.dart';
import '../core/words.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'icons.dart';
import 'warning.dart';

typedef ComponentBuilder = Widget Function(BuildContext context, Node node);

/// The widgets the server can name.
class Registry {
  /// Starts with the core catalog. [catalog] names yours, such as `coffee/1`, so the server can
  /// tell which components this version of the app has.
  Registry({String? catalog}) : catalogs = ['core/1', ?catalog] {
    registerCore(this);
    _hasOwnGrid = false;
    _isCore = false;
  }
  bool _isCore = true;

  final List<String> catalogs;

  /// Those that are core show by themselves that they are disabled.
  final Map<String, ({bool handlesTaps, bool isCore, ComponentBuilder build})> _components = {};
  bool _hasOwnGrid = false;

  /// Whether the app has a `grid` of its own, which is then no list.
  bool get hasOwnGrid => _hasOwnGrid;
  final Map<String, String Function(Element)> inputs = {'search': (_) => '', 'hidden': (_) => ''};
  final Map<String, IconData> _icons = {...coreIcons};
  final Map<String, ImageProvider> _images = {};
  final Map<String, String> sounds = {};

  /// Draws a tag with a widget of yours.
  ///
  /// If the server gives the element something to do, the whole widget becomes tappable. Pass
  /// [handlesTaps] to call [Node.perform] yourself instead.
  void component(String tag, ComponentBuilder build, {bool handlesTaps = false}) {
    _components[tag] = (handlesTaps: handlesTaps, isCore: _isCore, build: build);
    if (tag == 'grid') _hasOwnGrid = true;
  }

  /// Draws a tag that has a value, sent with the form it is in. Use [Node.value].
  ///
  /// [initial] is its value when the server gave none.
  void input(String tag, ComponentBuilder build, {String Function(Element)? initial}) {
    inputs[tag] = initial ?? (_) => '';
    component(tag, build, handlesTaps: true);
  }

  void icon(String name, IconData icon) => _icons[name] = icon;

  /// Names a picture that is built into the app, such as `AssetImage('assets/logo.png')`.
  void image(String name, ImageProvider image) => _images[name] = image;

  /// A sound the server can name, such as `assets/paid.wav`. Use WAV, which every platform can play.
  void sound(String name, String asset) => sounds[name] = asset;

  ({bool handlesTaps, bool isCore, ComponentBuilder build})? lookUp(String tag) => _components[tag];

  /// The icon with a name, or a question mark if this version of the app lacks it.
  IconData? iconNamed(String? name) => name == null ? null : _icons[name] ?? Icons.help_outline;
}

/// What a component gets: its element, and the one thing it can do.
class Node {
  Node(this.element, this._screen, this._scope, {this.isRow = false});

  final Element element;
  final Screen _screen;
  final HyperScope _scope;

  /// Whether it is a row of a list itself, rather than inside one.
  final bool isRow;

  String? string(String name) => element[name];
  int? integer(String name) => int.tryParse(element[name] ?? '');
  double? number(String name) => double.tryParse(element[name] ?? '');
  bool boolean(String name) => element[name] == 'true';
  String get text => element.text;

  /// Resolves an address against the screen's own. Null unless it is `http` or `https`.
  Uri? url(String name) {
    final text = element[name];
    final reference = text == null ? null : Uri.tryParse(text);
    if (reference == null) return null;
    final url = _screen.url.resolveUri(reference);
    return url.isScheme('http') || url.isScheme('https') ? url : null;
  }

  /// What the client says by itself, in the words that the app gave it.
  HyperWords get words => _scope.words;

  /// The icon that an attribute names, or a question mark if this version of the app lacks it.
  IconData? icon(String name) => _scope.registry.iconNamed(element[name]);

  /// The same for a name of your own.
  IconData iconNamed(String name) => _scope.registry.iconNamed(name)!;

  /// The built-in picture that an attribute names, or null if this version of the app lacks it.
  ImageProvider? image(String name) {
    final asset = element[name];
    final image = _scope.registry._images[asset];
    if (asset != null && image == null) {
      warn('No picture is registered as "$asset", for the $name of <${element.tag}>.');
    }
    return image;
  }

  /// Whether this element's request is running.
  bool get isBusy => _screen.busy.contains(element.uid);

  /// Whether the server has turned this element off. It then looks so, and does nothing, without any code.
  bool get isDisabled => element.isDisabled;

  /// Whether this element is chosen, also if only the user has said so and the server has yet to answer.
  bool get isSelected => _screen.guesses.isSelected(element);

  /// Runs what the server gave this element to do.
  void perform() => _scope.app.tap(element, _screen);

  /// Whether a tap on it does something.
  bool get isTappable => element.isTappable;

  /// The elements with a tag inside this one, also in a `slot`, for a component that draws them itself, such
  /// as the pins of a map. Each can do what the server gave it.
  List<Node> nodes(String tag) => [
    for (final child in drawn(element.children))
      if (child.tag == tag) at(child),
  ];

  /// The widgets for the elements inside this one.
  List<Widget> get children => [
    for (final child in buildElements(element.children, _screen))
      RowScope(key: child.key, isRow: false, child: child),
  ];

  /// The same component for another element of this screen.
  Node at(Element element) => Node(element, _screen, _scope);
  Screen get screen => _screen;

  /// When this element is due. Null if it isn't a countdown.
  DateTime? get end => _screen.timers[element.uid]?.at;
  DateTime now() => _scope.app.now();

  /// An input's value, as the server will get it.
  String get value => _scope.app.value(element, _screen);
  set value(String value) => enter(value);

  /// The file the user chose, in a component that takes the place of `file-field`. Its [value] is the name.
  PickedFile? get file => _screen.files[element.uid];

  /// Chooses another file, unless it is larger than `max-size`, or none. An image is made to fit
  /// `max-pixels` first.
  void pick(PickedFile? file) => _scope.app.pick(file, element, _screen);

  /// How much of the file has been sent, from 0 to 1. Null while it is not being sent.
  double? get progress => _screen.progress[element.uid];

  /// Sets the value to a suggestion of this element's.
  void fillIn(String value) => _scope.app.fillIn(value, element, _screen);

  /// The same with one of its options, whose request is sent if it has one.
  void chooseOption(Option option) => _scope.app.choose(option, element, _screen);

  /// How long `text-field` waits for the next key.
  static const typingDelay = Duration(milliseconds: 300);

  /// Sets the value, and waits [delay] for another one before it saves itself.
  void enter(String value, {Duration delay = Duration.zero}) =>
      _scope.app.enter(value, element, _screen, delay: delay);
}

/// Gives everything below a `HyperView` its app and registry.
class HyperScope extends InheritedWidget {
  const HyperScope({
    super.key,
    required this.app,
    required this.registry,
    this.pickFile,
    this.words = const HyperWords(),
    required super.child,
  });

  final HyperApp app;
  final Registry registry;
  final PickFile? pickFile;
  final HyperWords words;

  static HyperScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HyperScope>()!;

  @override
  bool updateShouldNotify(HyperScope old) =>
      app != old.app || registry != old.registry || pickFile != old.pickFile || words != old.words;
}
