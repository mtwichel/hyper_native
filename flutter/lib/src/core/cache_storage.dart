import 'cache_storage_none.dart' if (dart.library.io) 'cache_storage_files.dart' as device;

/// Where a `ScreenCache` keeps its files. What is asked for first happens first.
abstract interface class CacheStorage {
  Future<List<int>?> read(String file);
  void write(String file, List<int> data);
  void delete(List<String> files);

  /// Deletes every file but these.
  void keepOnly(Set<String> files);
}

/// Files in the app's own cache folder. There are none on the web.
CacheStorage deviceStorage(String folder) => device.storage(folder);

/// Whether this is a widget test, which can't wait for the system.
bool get isTest => device.isTest;

/// Keeps nothing.
class NoStorage implements CacheStorage {
  @override
  Future<List<int>?> read(String file) async => null;
  @override
  void write(String file, List<int> data) {}
  @override
  void delete(List<String> files) {}
  @override
  void keepOnly(Set<String> files) {}
}
