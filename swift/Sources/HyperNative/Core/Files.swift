import Foundation
import UniformTypeIdentifiers

/// A file that the user chose. The app has a copy of its own, for as long as it runs.
public struct PickedFile: Sendable, Equatable {
  public let name: String
  /// Such as `image/jpeg`.
  public let type: String
  /// In bytes.
  public let size: Int
  let url: URL

  init(name: String, type: String, size: Int, url: URL) {
    (self.name, self.type, self.size, self.url) = (name, type, size, url)
  }

  /// Copies a file that another app or the system may take away again.
  init(copying original: URL) throws {
    let copy = try Self.newFolder().appending(path: original.lastPathComponent)
    try FileManager.default.copyItem(at: original, to: copy)
    self.init(
      name: original.lastPathComponent,
      type: UTType(filenameExtension: original.pathExtension)?.preferredMIMEType ?? "application/octet-stream",
      size: try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0, url: copy)
  }

  static func newFolder() throws -> URL {
    let folder = folder.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// Empty at first, since nothing that was chosen outlives the app.
  private static let folder: URL = {
    let folder = FileManager.default.temporaryDirectory.appending(path: "HyperNative files")
    try? FileManager.default.removeItem(at: folder)
    return folder
  }()
}

/// A size as people write it. Rounded down, so that nothing larger is promised.
func sizeText(_ bytes: Int, _ words: Words) -> String {
  if bytes < 1000 { return words.bytes(bytes) }
  let (unit, name) = bytes >= 1_000_000 ? (1_000_000, "MB") : (1000, "KB")
  let tenths = bytes * 10 / unit
  return "\(tenths / 10)\(tenths % 10 == 0 ? "" : ".\(tenths % 10)") \(name)"
}

/// What `accept` allows, such as `image/*,.pdf`.
struct AcceptedTypes {
  let types: [UTType]
  /// The kinds that the photo library has. Empty if it has nothing to offer.
  let inLibrary: [UTType]

  init(_ accept: String?) {
    let names = (accept ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    let groups: [String: UTType] = ["image/*": .image, "video/*": .movie, "audio/*": .audio, "text/*": .text]
    let known = names.compactMap { name in
      groups[name] ?? (name.hasPrefix(".") ? UTType(filenameExtension: String(name.dropFirst())) : UTType(mimeType: name))
    }
    types = known.isEmpty ? [.item] : known
    inLibrary = known.isEmpty ? [.image, .movie] : known.filter { $0.conforms(to: .image) || $0.conforms(to: .movie) }
  }
}

/// What a request carries.
struct RequestBody: Sendable {
  let type: String
  let data: Data
  /// Gets how much has been sent, from 0 to 1.
  var onProgress: (@Sendable (Double) -> Void)?

  static func form(_ values: [(name: String, value: String)]) -> RequestBody {
    RequestBody(type: "application/x-www-form-urlencoded", data: Data(FormEncoding.encode(values).utf8))
  }

  /// A value of a form, or a file until it has been uploaded to the address in `upload`.
  struct Part: Sendable {
    let name: String
    var text: String?
    var file: PickedFile?
    var upload: String?
    let uid: Int
  }

  static func multipart(_ parts: [Part]) async throws -> RequestBody {
    // Not on the main actor, since it reads whole files.
    try await Task.detached {
      let boundary = "hyper-\(UUID().uuidString)"
      func quoted(_ text: String) -> String {
        let escaped = text.replacing("\"", with: "%22").replacing("\r", with: "%0D").replacing("\n", with: "%0A")
        return "\"\(escaped)\""
      }
      var data = Data()
      for part in parts {
        data.append(Data("--\(boundary)\r\nContent-Disposition: form-data; ".utf8))
        data.append(Data("name=\(quoted(part.name))".utf8))
        if let text = part.text {
          data.append(Data("\r\n\r\n\(text)".utf8))
        } else if let file = part.file {
          data.append(Data("; filename=\(quoted(file.name))\r\nContent-Type: \(file.type)\r\n\r\n".utf8))
          data.append(try Data(contentsOf: file.url))
        }
        data.append(Data("\r\n".utf8))
      }
      data.append(Data("--\(boundary)--\r\n".utf8))
      return RequestBody(type: "multipart/form-data; boundary=\(boundary)", data: data)
    }.value
  }
}

struct TooLarge: Error {}

extension HyperApp {
  /// Stores the file that the user chose, unless it is too large. Nil takes it away again.
  /// An image is made smaller first if it has to be, which the task is for.
  @discardableResult
  func pick(_ file: PickedFile?, for element: Element, on screen: Screen) -> Task<Bool, Never>? {
    if isDisabled(element, on: screen) { return nil }
    let key = screen.content.flatMap { fields(in: $0).first { $0.element.uid == element.uid }?.key }
    if let key { screen.shrinking.removeValue(forKey: key)?.cancel() }
    guard let file, let key, file.canShrink, let pixels = element["max-pixels"].flatMap({ Int($0) }), pixels > 0 else {
      store(file, for: element, on: screen)
      return nil
    }
    let task = Task {
      let smaller = await file.shrunk(to: pixels)
      if Task.isCancelled { return true }
      screen.shrinking[key] = nil
      // An answer may have replaced the input meanwhile.
      guard let field = screen.content.flatMap({ fields(in: $0).first { $0.key == key } }) else { return true }
      return store(smaller ?? file, for: field.element, on: screen)
    }
    screen.shrinking[key] = task
    return task
  }

  /// False if the file is too large.
  @discardableResult
  private func store(_ file: PickedFile?, for element: Element, on screen: Screen) -> Bool {
    if let file, let limit = element["max-size"].flatMap({ Int($0) }), file.size > limit {
      under(screen).errorMessage = words.fileTooLarge(sizeText(limit, words))
      return false
    }
    // Another file can have the same name.
    screen.drafts[element.uid] = nil
    screen.files[element.uid] = file
    enter(file?.name ?? initialValue(of: element), into: element, on: screen)
    return true
  }

  func files(on screen: Screen) -> [String: PickedFile] {
    guard let content = screen.content, !screen.files.isEmpty else { return [:] }
    let files = fields(in: content).compactMap { field in screen.files[field.element.uid].map { (field.key, $0) } }
    return Dictionary(files, uniquingKeysWith: { _, last in last })
  }

  /// No answer brings a file back, so it stays chosen when markup replaces its input.
  func keep(_ files: [String: PickedFile], on screen: Screen) {
    guard let content = screen.content, !files.isEmpty || !screen.files.isEmpty else { return }
    let old = screen.files
    screen.files = [:]
    for (element, _, key) in fields(in: content) where element.tag == "file-field" {
      guard let file = old[element.uid] ?? files[key] else { continue }
      screen.files[element.uid] = file
      screen.drafts[element.uid] = file.name
    }
  }

  func parts(of source: Element, on screen: Screen) -> [RequestBody.Part] {
    sentFields(in: source).flatMap { element, name, _ -> [RequestBody.Part] in
      let uid = element.uid
      if element.tag == "file-field" {
        return screen.files[uid].map { [.init(name: name, file: $0, upload: element["upload"], uid: uid)] } ?? []
      }
      return element.sent(as: name, value: value(of: element, on: screen)).map { .init(name: $0.name, text: $0.value, uid: uid) }
    }
  }
}
