import 'dart:async';
import 'dart:js_interop';
import 'dart:math';
import 'dart:ui_web' show assetManager;

import 'package:flutter/foundation.dart';

import '../core/files.dart';
import '../core/location.dart';
import '../core/message.dart';
import '../core/shared.dart';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Window? open(String url, String target, [String features]);
  external set opener(JSAny? page);
  external _Location get location;
  external _Document get document;
  external _Navigator get navigator;
  external bool? get isSecureContext;
  external void addEventListener(String type, JSFunction listener, bool isEarly);
  external void removeEventListener(String type, JSFunction listener, bool isEarly);
}

extension type _Location(JSObject _) implements JSObject {
  external set href(String url);
}

extension type _Navigator(JSObject _) implements JSObject {
  @JS('share')
  external JSAny? get sharing;
  external JSPromise<JSAny?> share(_Data data);
  external _Geolocation? get geolocation;
}

extension type _Geolocation(JSObject _) implements JSObject {
  external void getCurrentPosition(JSFunction found, JSFunction failed, _PositionOptions options);
}

extension type _PositionOptions._(JSObject _) implements JSObject {
  external factory _PositionOptions({bool enableHighAccuracy, int timeout, int maximumAge});
}

extension type _Position(JSObject _) implements JSObject {
  external _Place get coords;
}

extension type _Place(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
  external double get accuracy;
}

extension type _PositionError(JSObject _) implements JSObject {
  external int get code;
}

extension type _Data._(JSObject _) implements JSObject {
  _Data() : this._(JSObject());
  external set title(String title);
  external set text(String text);
  external set url(String url);
}

extension type _Document(JSObject _) implements JSObject {
  external bool get hidden;
  external JSObject createElement(String tag);
}

@JS('URL.createObjectURL')
external String _createUrl(_Blob blob);
@JS('URL.revokeObjectURL')
external void _revokeUrl(String url);

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external _Blob(JSArray<JSAny> parts, _BlobOptions options);
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _BlobOptions._(JSObject _) implements JSObject {
  external factory _BlobOptions({String type});
}

extension type _Image(JSObject _) implements JSObject {
  external set src(String url);
  external int get naturalWidth;
  external int get naturalHeight;
  external JSPromise<JSAny?> decode();
}

extension type _Canvas(JSObject _) implements JSObject {
  external set width(int width);
  external set height(int height);
  external _Drawing getContext(String kind);
  external void toBlob(JSFunction done, String type, double quality);
}

extension type _Drawing(JSObject _) implements JSObject {
  external set imageSmoothingQuality(String quality);
  external void drawImage(_Image image, int x, int y, int width, int height);
  external _Pixels getImageData(int x, int y, int width, int height);
}

extension type _Pixels(JSObject _) implements JSObject {
  external JSUint8ClampedArray get data;
}

/// The same picture, with no side longer than [pixels]. Null if it is no larger, or can't be read here.
Future<PickedFile?> shrinkImage(PickedFile file, int pixels) async {
  // It has no pixels of its own.
  if (file.type == 'image/svg+xml') return null;
  final bytes = Uint8List.fromList(await file.read());
  final url = _createUrl(_Blob([bytes.toJS].toJS, _BlobOptions(type: file.type)));
  try {
    final image = _Image(_window.document.createElement('img'))..src = url;
    await image.decode().toDart;
    // The browser has turned it the right way up already.
    final scale = pixels / max(image.naturalWidth, image.naturalHeight);
    if (scale >= 1) return null;
    final width = max(1, (image.naturalWidth * scale).round());
    final height = max(1, (image.naturalHeight * scale).round());
    final canvas = _Canvas(_window.document.createElement('canvas'))
      ..width = width
      ..height = height;
    final drawing = canvas.getContext('2d')
      ..imageSmoothingQuality = 'high'
      ..drawImage(image, 0, 0, width, height);
    final colors = drawing.getImageData(0, 0, width, height).data.toDart;
    var isPng = file.type == 'image/png';
    for (var alpha = 3; alpha < colors.length && !isPng; alpha += 4) {
      isPng = colors[alpha] < 255;
    }
    final type = isPng ? 'image/png' : 'image/jpeg';
    final done = Completer<_Blob?>();
    canvas.toBlob(((_Blob? blob) => done.complete(blob)).toJS, type, 0.85);
    final blob = await done.future;
    if (blob == null) return null;
    return shrunk(file, type: type, bytes: (await blob.arrayBuffer().toDart).toDart.asUint8List());
  } on Object {
    return null;
  } finally {
    _revokeUrl(url);
  }
}

/// Opens an address outside the app. Returns what to tell the user if that may not have worked.
Future<Message?> openOutside(Uri url) async {
  if (url.isScheme('http') || url.isScheme('https')) {
    // With "noopener" the browser would not say whether it blocked this, as it may some time after a tap.
    final page = _window.open('about:blank', '_blank');
    if (page == null) {
      return Message(
        'The browser blocked a new tab.',
        action: (label: 'Open', run: () => _window.open('$url', '_blank', 'noopener')),
      );
    }
    page.opener = null;
    page.location.href = '$url';
    return null;
  }
  // A page can't ask whether an app took it, but can see that the user went there.
  var hasLeft = false;
  final leave = ((JSAny? _) => hasLeft = true).toJS;
  const signs = ['blur', 'pagehide', 'visibilitychange'];
  for (final sign in signs) {
    _window.addEventListener(sign, leave, true);
  }
  _window.location.href = '$url';
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  for (final sign in signs) {
    _window.removeEventListener(sign, leave, true);
  }
  if (hasLeft || _window.document.hidden) return null;
  return Message('If nothing opened, no app on this device can open this.');
}

/// Opens the system's share sheet. False if this browser has none, or refuses it.
Future<bool> shareOutside(Shared shared) async {
  final navigator = _window.navigator;
  if (navigator.sharing == null) return false;
  final Shared(:text, :url, :subject) = shared;
  final isUrl = url == null && RegExp(r'^https?://\S+$').hasMatch(text ?? '');
  final data = _Data();
  if (subject != null) data.title = subject;
  if (text != null && !isUrl) data.text = text;
  if (isUrl ? text : url case final url?) data.url = url;
  try {
    await navigator.share(data).toDart;
    return true;
  } on Object catch (error) {
    // The user changed their mind.
    return '$error'.contains('AbortError');
  }
}

@JS('AudioContext')
extension type _Audio._(JSObject _) implements JSObject {
  external _Audio();
  external String get state;
  external JSPromise<JSAny?> resume();
  external JSPromise<JSObject> decodeAudioData(JSArrayBuffer bytes);
  external _Source createBufferSource();
  external JSObject get destination;
}

extension type _Source(JSObject _) implements JSObject {
  external set buffer(JSObject buffer);
  external void connect(JSObject to);
  external void start();
}

@JS('fetch')
external JSPromise<_Fetched> _fetch(String url);

extension type _Fetched(JSObject _) implements JSObject {
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

final _audio = _Audio();
final _sounds = <String, Future<JSObject>>{};

/// Plays a sound of the app's, on top of any music. A browser allows that once the user has done something.
Future<void> playSound(String asset) async {
  try {
    final buffer = await (_sounds[asset] ??= _load(asset));
    if (_audio.state != 'running') await _audio.resume().toDart.timeout(const Duration(seconds: 1));
    _audio.createBufferSource()
      ..buffer = buffer
      ..connect(_audio.destination)
      ..start();
  } on Object catch (error) {
    _sounds.remove(asset);
    debugPrint('HyperNative: $error');
  }
}

Future<JSObject> _load(String asset) async {
  final answer = await _fetch(assetManager.getAssetUrl(asset)).toDart;
  return _audio.decodeAudioData(await answer.arrayBuffer().toDart).toDart;
}

/// Asks the browser where the user is, which asks the user whether it may.
Future<Location> locateUser({required bool isPrecise}) {
  final geolocation = _window.navigator.geolocation;
  // Without https a browser never asks, and says that the user refused.
  if (geolocation == null || _window.isSecureContext == false) {
    return Future.value(const NoLocation.unavailable());
  }
  final answer = Completer<Location>();
  geolocation.getCurrentPosition(
    ((_Position position) {
      final _Place(:latitude, :longitude, :accuracy) = position.coords;
      answer.complete(GrantedLocation(latitude, longitude, accuracy));
    }).toJS,
    ((_PositionError error) => answer.complete(
      error.code == 1 ? const NoLocation.denied() : const NoLocation.unavailable(),
    )).toJS,
    _PositionOptions(enableHighAccuracy: isPrecise, timeout: 20000, maximumAge: isPrecise ? 0 : 300000),
  );
  return answer.future;
}
