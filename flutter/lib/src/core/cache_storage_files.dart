import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'cache_storage.dart';

final isTest = Platform.environment.containsKey('FLUTTER_TEST');

/// A widget test can't wait for files, and should not find those of an earlier one.
CacheStorage storage(String folder) => isTest
    ? NoStorage()
    : FileCacheStorage(() async {
        final cache = await getApplicationCacheDirectory();
        return Directory('${cache.path}/hyper_native/$folder');
      });

/// Files in a folder that other apps can't read. If one can't be written, there is just no copy.
class FileCacheStorage implements CacheStorage {
  FileCacheStorage(this._find);
  final Future<Directory> Function() _find;
  late final Future<Directory> _folder = _find();
  Future<void> _last = Future.value();

  Future<T?> _next<T>(Future<T> Function(Directory) action) {
    final result = _last.then<T?>((_) async {
      try {
        return await action(await _folder);
      } on Exception {
        return null;
      }
    });
    _last = result;
    return result;
  }

  @override
  Future<List<int>?> read(String file) => _next((folder) => File('${folder.path}/$file').readAsBytes());

  @override
  void write(String file, List<int> data) => unawaited(
    _next((folder) async {
      await folder.create(recursive: true);
      // So that a file is never half there.
      final part = await File('${folder.path}/$file.new').writeAsBytes(data);
      await part.rename('${folder.path}/$file');
    }),
  );

  @override
  void delete(List<String> files) {
    for (final file in files) {
      unawaited(_next((folder) => File('${folder.path}/$file').delete()));
    }
  }

  @override
  void keepOnly(Set<String> files) => unawaited(
    _next((folder) async {
      if (!folder.existsSync()) return;
      await for (final file in folder.list()) {
        if (!files.contains(file.uri.pathSegments.last)) await file.delete();
      }
    }),
  );
}
