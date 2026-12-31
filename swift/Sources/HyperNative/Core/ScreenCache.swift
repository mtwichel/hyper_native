import CryptoKit
import Foundation

/// A screen or shell that the server allowed the app to keep.
struct Copy: Codable {
  enum Use { case fresh, whileRevalidating, onError }

  /// `app` or `screen`, and the URL.
  var key: String
  var url: URL
  /// The file with the markup.
  var file: String
  var size: Int
  var etag: String?
  var groups: Set<String>
  var times: CacheTimes
  /// When the server made the answer.
  var madeAt: Date
  var usedAt: Date

  /// How it may be used now. Nil if only its `ETag` is of any use.
  func use(at now: Date) -> Use? {
    let age = now.timeIntervalSince(madeAt)
    if age < times.maxAge { return .fresh }
    if age < times.maxAge + times.whileRevalidating { return .whileRevalidating }
    return canCover(at: now) ? .onError : nil
  }

  /// Whether it may be shown when the server can't be reached.
  func canCover(at now: Date) -> Bool { now.timeIntervalSince(madeAt) < times.maxAge + times.onError }

  /// Also when the clock was moved back to before the copy was made.
  func isOver(at now: Date) -> Bool { now < madeAt || use(at: now) == nil }
}

/// What `Cache-Control` allows, in seconds.
struct CacheTimes: Codable, Equatable {
  var maxAge = 0.0
  var whileRevalidating = 0.0
  var onError = 0.0

  /// Nil if the answer may not be kept.
  init?(_ header: String) {
    var values: [String: String] = [:]
    for part in header.split(separator: ",") {
      let pair = part.split(separator: "=", maxSplits: 1).map {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
      }
      if let name = pair.first { values[name.lowercased()] = pair.count > 1 ? pair[1] : "" }
    }
    func seconds(_ name: String) -> Double { values[name].flatMap(Int.init).map { Double(max($0, 0)) } ?? 0 }
    maxAge = seconds("max-age")
    if values["must-revalidate"] == nil {
      whileRevalidating = seconds("stale-while-revalidate")
      onError = seconds("stale-if-error")
    }
    if values["no-store"] != nil || values["no-cache"] != nil || maxAge + whileRevalidating + onError == 0 { return nil }
  }
}

/// Where a `ScreenCache` keeps its files. What is asked for first happens first.
protocol CacheStorage: Sendable {
  func read(_ file: String) async -> Data?
  func write(_ file: String, _ data: Data)
  func delete(_ files: [String])
  /// Deletes every file but these.
  func keepOnly(_ files: Set<String>)
}

/// The rules for "The on-device cache" in docs/protocol.md that are about keeping copies.
/// `HyperApp` has those about showing them.
@MainActor
final class ScreenCache {
  private struct Index: Codable {
    var reader = ""
    /// Whether any copy was made with a token.
    var hasToken = false
    var copies: [String: Copy] = [:]
  }

  private static var shared: [URL: ScreenCache] = [:]
  private static let indexFile = "index.json"
  /// Not a copy: it has no times, and stays when the copies are cleared.
  private static let themeFile = "theme.json"

  private let storage: any CacheStorage
  private let limit: Int
  let now: () -> Date
  private var index = Index()
  private var isOpen = false

  /// Counts what makes copies out of date, so that an answer from before is not kept.
  private(set) var clock = 0
  private var changed: [String: Int] = [:]
  private var clearedAt = 0

  init(storage: any CacheStorage, limit: Int = 20_000_000, now: @escaping () -> Date = { .now }) {
    self.storage = storage
    self.limit = limit
    self.now = now
  }

  /// The one for an app's server, which all windows of the app use.
  static func shared(for home: URL) -> ScreenCache {
    if let cache = shared[home] { return cache }
    let name = SHA256.hash(data: Data(home.absoluteString.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    let cache = ScreenCache(
      storage: FileCacheStorage(folder: .cachesDirectory.appending(path: "hyper_native/\(name)")))
    shared[home] = cache
    return cache
  }

  var hasToken: Bool { index.hasToken }

  /// Reads what earlier runs kept.
  func open(for reader: String) async {
    if !isOpen {
      let data = await storage.read(Self.indexFile)
      // Another window may have been first.
      if !isOpen {
        isOpen = true
        index = data.flatMap { try? JSONDecoder().decode(Index.self, from: $0) } ?? Index()
        storage.keepOnly(Set(index.copies.values.map(\.file)).union([Self.indexFile, Self.themeFile]))
      }
    }
    keep(for: reader)
    remove { $0.isOver(at: self.now()) }
  }

  func theme() async -> SavedTheme? {
    await storage.read(Self.themeFile).flatMap { try? JSONDecoder().decode(SavedTheme.self, from: $0) }
  }

  func keep(_ theme: SavedTheme?) {
    if let data = theme.flatMap({ try? JSONEncoder().encode($0) }) {
      storage.write(Self.themeFile, data)
    } else {
      storage.delete([Self.themeFile])
    }
  }

  /// Forgets everything made for another `reader`: other components, or another time zone or language.
  func keep(for reader: String) {
    if index.reader == reader { return }
    clear()
    index.reader = reader
  }

  private func key(_ kind: String, _ url: URL) -> String {
    "\(kind) \(url.absoluteString.prefix { $0 != "#" })"
  }

  func contains(_ kind: String, _ url: URL) -> Bool { index.copies[key(kind, url)] != nil }

  func find(_ kind: String, _ url: URL) async -> (copy: Copy, data: Data)? {
    let key = key(kind, url)
    guard let copy = index.copies[key], !copy.isOver(at: now()) else { return nil }
    index.copies[key]?.usedAt = now()
    guard let data = await storage.read(copy.file) else {
      remove { $0.file == copy.file }
      return nil
    }
    // It may have gone in the meantime.
    return index.copies[key]?.file == copy.file ? (copy, data) : nil
  }

  /// Keeps an answer if it may be kept. `start` is the `clock` when the request was sent.
  @discardableResult
  func store(
    _ kind: String, asked: URL, _ response: HTTPURLResponse, _ data: Data, since start: Int, withToken: Bool
  ) -> String? {
    guard let url = response.url else { return nil }
    let key = key(kind, url)
    let asked = self.key(kind, asked)
    remove { $0.key == key || $0.key == asked }
    let groups = response.quotedList("Cache-Groups")
    let etag = response.value(forHTTPHeaderField: "ETag")
    guard let times = CacheTimes(response.value(forHTTPHeaderField: "Cache-Control") ?? ""),
      response.value(forHTTPHeaderField: "Vary")?.contains("*") != true, data.count <= limit,
      isUnchanged(url, groups, since: start)
    else { return etag }

    let copy = Copy(
      key: key, url: url, file: "\(UUID().uuidString).xml", size: data.count, etag: etag, groups: groups,
      times: times, madeAt: madeAt(response), usedAt: now())
    index.copies[key] = copy
    index.hasToken = index.hasToken || withToken
    storage.write(copy.file, data)
    var size = index.copies.values.reduce(0) { $0 + $1.size }
    var dropped: Set<String> = []
    for old in index.copies.values.sorted(by: { $0.usedAt < $1.usedAt }) where size > limit && old.key != key {
      dropped.insert(old.key)
      size -= old.size
    }
    if dropped.isEmpty { save() } else { remove { dropped.contains($0.key) } }
    return etag
  }

  /// The copy after a 304, which makes it new again.
  func confirm(_ copy: Copy, _ response: HTTPURLResponse, since start: Int) -> Copy {
    var copy = copy
    copy.madeAt = madeAt(response)
    if response.value(forHTTPHeaderField: "Cache-Groups") != nil { copy.groups = response.quotedList("Cache-Groups") }
    var mayStay = true
    if let header = response.value(forHTTPHeaderField: "Cache-Control") {
      if let times = CacheTimes(header) { copy.times = times } else { mayStay = false }
    }
    if index.copies[copy.key]?.file == copy.file {
      if mayStay, isUnchanged(copy.url, copy.groups, since: start) {
        index.copies[copy.key] = copy
        save()
      } else {
        remove { $0.key == copy.key }
      }
    }
    return copy
  }

  private func madeAt(_ response: HTTPURLResponse) -> Date {
    now().addingTimeInterval(-Double(max(response.value(forHTTPHeaderField: "Age").flatMap(Int.init) ?? 0, 0)))
  }

  private func isUnchanged(_ url: URL, _ groups: Set<String>, since start: Int) -> Bool {
    clearedAt <= start && changed["url \(key("", url))", default: 0] <= start
      && groups.allSatisfy { changed["group \($0)", default: 0] <= start }
  }

  /// After a successful change that was sent to `url`.
  func invalidate(_ groups: Set<String>, _ url: URL) {
    clock += 1
    changed["url \(key("", url))"] = clock
    for group in groups { changed["group \(group)"] = clock }
    let place = key("", url)
    remove { !$0.groups.isDisjoint(with: groups) || self.key("", $0.url) == place }
  }

  func delete(_ kind: String, _ url: URL) {
    let key = key(kind, url)
    remove { $0.key == key }
  }

  /// Forgets everything, such as when someone else may be signed in.
  func clear() {
    clock += 1
    clearedAt = clock
    changed = [:]
    index = Index(reader: index.reader)
    save()
    storage.keepOnly([Self.indexFile, Self.themeFile])
  }

  private func remove(where isGone: (Copy) -> Bool) {
    let gone = index.copies.values.filter(isGone)
    if gone.isEmpty { return }
    for copy in gone { index.copies[copy.key] = nil }
    // In this order, the index never names a file that has gone.
    save()
    storage.delete(gone.map(\.file))
  }

  private func save() {
    if let data = try? JSONEncoder().encode(index) { storage.write(Self.indexFile, data) }
  }
}

/// Files in a folder that other apps can't read. If one can't be written, there is just no copy.
final class FileCacheStorage: CacheStorage {
  private let folder: URL
  private let queue = DispatchQueue(label: "HyperNative.cache", qos: .userInitiated)

  init(folder: URL) { self.folder = folder }

  func read(_ file: String) async -> Data? {
    await withCheckedContinuation { done in
      queue.async { [folder] in done.resume(returning: try? Data(contentsOf: folder.appending(path: file))) }
    }
  }

  func write(_ file: String, _ data: Data) {
    queue.async { [folder] in
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try? data.write(to: folder.appending(path: file), options: .atomic)
    }
  }

  func delete(_ files: [String]) {
    queue.async { [folder] in
      for file in files { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
    }
  }

  func keepOnly(_ files: Set<String>) {
    queue.async { [folder] in
      let all = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
      for file in all where !files.contains(file) { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
    }
  }
}
