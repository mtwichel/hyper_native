/// What the client says by itself, in the user's language. Everything that is left out is English.
///
/// A `label`, `placeholder` or `confirm-label` from the server is used instead. docs/words.md lists them all.
class HyperWords {
  const HyperWords({
    // Messages
    this.unreachable = "Can't reach the server. Check your connection and try again.",
    this.somethingWrong = 'Something went wrong. Please try again.',
    this.uploadFailed = 'The file could not be uploaded. Please try again.',
    this.tooLarge = 'That is too large to send.',
    this.fileTooLarge = _fileTooLarge,
    this.bytes = _bytes,
    this.fileNotOpened = 'That file could not be opened. Please try again.',
    this.showingOld = _showingOld,
    this.loadFailed = "Couldn't load this",
    this.signInNotOpened = "Couldn't open the page to sign in.",
    this.signInFailed = "Signing in didn't work. Please try again.",
    this.noApp = 'No app on this device can open this.',
    this.maybeNoApp = 'If nothing opened, no app on this device can open this.',
    this.tabBlocked = 'The browser blocked a new tab.',
    this.copied = 'Copied',
    this.notCopied = "Couldn't copy this.",
    // Buttons
    this.retry = 'Try again',
    this.ok = 'OK',
    this.cancel = 'Cancel',
    this.discard = 'Discard',
    this.more = 'More',
    this.open = 'Open',
    this.choose = 'Choose',
    this.clear = _clear,
    this.clearSearch = 'Clear search',
    this.photoLibrary = 'Photo library',
    this.files = 'Files',
    this.chooseFile = 'Choose a file',
    this.removeFile = 'Remove file',
    this.search = 'Search',
    this.add = 'Add',
    this.addValue = _addValue,
    this.remove = _remove,
    // Read aloud
    this.selected = 'Selected',
    this.sending = 'Sending',
    this.image = 'Image',
    this.openFullScreen = 'open full screen',
    this.play = 'Play',
    this.pause = 'Pause',
    this.showControls = 'Show controls',
    this.hideControls = 'Hide controls',
    this.soundOn = 'Turn sound on',
    this.soundOff = 'Turn sound off',
    this.fullScreen = 'Full screen',
    this.leaveFullScreen = 'Leave full screen',
    this.decrease = _decrease,
    this.increase = _increase,
    this.timeLeft = 'Time left',
    this.duration = _duration,
    this.suggestions = _suggestions,
    this.qrCode = 'QR code',
    this.barcode = 'Barcode',
    this.map = 'Map',
    this.pin = 'Pin',
  });

  final String unreachable;
  final String somethingWrong;
  final String uploadFailed;
  final String tooLarge;

  /// Takes the largest size, such as `5 MB`.
  final String Function(String size) fileTooLarge;

  /// That size if it is less than a `KB`.
  final String Function(int count) bytes;
  final String fileNotOpened;

  /// Takes a time, with the day before it unless that is today.
  final String Function(String time) showingOld;
  final String loadFailed;
  final String signInNotOpened;
  final String signInFailed;
  final String noApp;
  final String maybeNoApp;
  final String tabBlocked;
  final String copied;
  final String notCopied;

  final String retry;
  final String ok;
  final String cancel;
  final String discard;
  final String more;
  final String open;
  final String choose;
  final String Function(String label) clear;
  final String clearSearch;
  final String photoLibrary;
  final String files;
  final String chooseFile;
  final String removeFile;
  final String search;
  final String add;
  final String Function(String text) addValue;
  final String Function(String label) remove;

  final String selected;
  final String sending;
  final String image;

  /// What a tap on an image does, which Android reads after "Double tap to".
  final String openFullScreen;
  final String play;
  final String pause;
  final String showControls;
  final String hideControls;
  final String soundOn;
  final String soundOff;
  final String fullScreen;
  final String leaveFullScreen;
  final String Function(String label) decrease;
  final String Function(String label) increase;
  final String timeLeft;

  /// Says how much time is left. With hours, the seconds are 0.
  final String Function(int hours, int minutes, int seconds) duration;
  final String Function(int count) suggestions;
  final String qrCode;
  final String barcode;
  final String map;
  final String pin;
}

String _fileTooLarge(String size) => 'That file is too large. Choose one of at most $size.';
String _bytes(int count) => '$count bytes';
String _showingOld(String time) => "Can't reach the server. Showing what was here at $time.";
String _clear(String label) => 'Clear $label';
String _addValue(String text) => 'Add “$text”';
String _remove(String label) => 'Remove $label';
String _decrease(String label) => 'Decrease $label';
String _increase(String label) => 'Increase $label';
String _suggestions(int count) => count == 1 ? '1 suggestion' : '$count suggestions';

String _duration(int hours, int minutes, int seconds) {
  final parts = [
    for (final (count, unit) in [(hours, 'hour'), (minutes, 'minute'), (seconds, 'second')])
      if (count > 0) '$count $unit${count == 1 ? '' : 's'}',
  ];
  return parts.isEmpty ? '0 seconds' : parts.join(' ');
}
