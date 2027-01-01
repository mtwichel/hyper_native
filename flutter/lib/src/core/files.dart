import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'words.dart';

/// A file that the user chose. [size] is in bytes, and [read] gets its content once it is sent.
class PickedFile {
  PickedFile({required this.name, required this.type, required this.size, required this.read});
  final String name;

  /// Such as `image/jpeg`.
  final String type;
  final int size;
  final Future<List<int>> Function() read;
}

/// A value of a form, or a file until it has been uploaded to the address in [upload].
class Part {
  Part(this.name, this.uid, {this.text, this.file, this.upload});
  final String name;
  final int uid;
  String? text;
  final PickedFile? file;
  final String? upload;
}

/// Where the user wants to choose a file from.
enum FileSource { photos, files }

/// Opens the system's picker, and returns null if the user chose nothing. `accept` has types and
/// endings, such as `image/*` and `.pdf`, and is empty if any file will do.
typedef PickFile = Future<PickedFile?> Function(FileSource source, List<String> accept);

/// What `accept` allows, one by one.
List<String> acceptedTypes(String? accept) => [
  for (final type in (accept ?? '').split(','))
    if (type.trim().toLowerCase() case final name when name.isNotEmpty) name,
];

/// A size as people write it. Rounded down, so that nothing larger is promised.
String sizeText(int bytes, HyperWords words) {
  if (bytes < 1000) return words.bytes(bytes);
  final (unit, name) = bytes >= 1000000 ? (1000000, 'MB') : (1000, 'KB');
  final tenths = bytes * 10 ~/ unit;
  return '${tenths ~/ 10}${tenths % 10 == 0 ? '' : '.${tenths % 10}'} $name';
}

/// Makes an image fit a number of pixels, or returns null to leave it as it is.
typedef Shrink = Future<PickedFile?> Function(PickedFile file, int pixels);

/// Whether `max-pixels` is for it. A GIF would lose its animation.
bool canShrink(PickedFile file) => file.type.startsWith('image/') && file.type != 'image/gif';

/// The same picture after [Shrink], which made it a PNG or a JPEG.
PickedFile shrunk(PickedFile file, {required String type, required List<int> bytes}) {
  final ending = type == 'image/png' ? '.png' : '.jpg';
  final name = file.type == type ? file.name : file.name.replaceFirst(RegExp(r'(?<=.)\.[^.]*$'), '') + ending;
  return PickedFile(name: name, type: type, size: bytes.length, read: () async => bytes);
}

/// What a request carries.
class RequestBody {
  RequestBody(this.type, {this.text, this.bytes, this.onProgress});
  RequestBody.form(String values) : this('application/x-www-form-urlencoded', text: values);
  final String type;
  final String? text;
  final List<int>? bytes;

  /// Gets how much has been sent, from 0 to 1.
  final void Function(double sent)? onProgress;

  static Future<RequestBody> multipart(List<Part> parts, void Function(double) onProgress) async {
    final random = Random.secure();
    final boundary = 'hyper-${List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join()}';
    String quoted(String text) =>
        '"${text.replaceAll('"', '%22').replaceAll('\r', '%0D').replaceAll('\n', '%0A')}"';
    final bytes = BytesBuilder(copy: false);
    void write(String text) => bytes.add(utf8.encode(text));
    for (final part in parts) {
      write('--$boundary\r\nContent-Disposition: form-data; name=${quoted(part.name)}');
      if (part case Part(text: null, :final file?)) {
        write('; filename=${quoted(file.name)}\r\nContent-Type: ${file.type}\r\n\r\n');
        bytes.add(await file.read());
      } else {
        write('\r\n\r\n${part.text}');
      }
      write('\r\n');
    }
    write('--$boundary--\r\n');
    return RequestBody(
      'multipart/form-data; boundary=$boundary',
      bytes: bytes.takeBytes(),
      onProgress: onProgress,
    );
  }
}
