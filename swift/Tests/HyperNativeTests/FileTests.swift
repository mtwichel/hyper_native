import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import HyperNative

/// The same rules as files.test.ts, FileTest.kt and files_test.dart.
@MainActor
final class FileTests {
  let server = FakeServer()
  var app: HyperApp!

  func start(_ screen: String) async {
    server.on("GET /", "<app href=\"/form\"/>")
    server.on("GET /form", screen)
    let empty: @Sendable (Element) -> String = { _ in "" }
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: ["text-field": empty, "file-field": empty, "multi-picker": empty],
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
    await app.start()
  }

  func form(_ attributes: String = "", _ field: String = "") -> String {
    """
    <screen title="Home"><form id="f" post="/send" \(attributes)><text-field id="note" name="note" value="hi"/>
    <multi-picker name="tag" value="a&#10;b"/><file-field id="photo" name="photo" max-size="2500000" \(field)/></form>
    <button id="send" submit="f"/></screen>
    """
  }

  var visible: Screen { app.visibleScreen! }
  func find(_ id: String) throws -> Element { try #require(visible.content?.first { $0.id == id }) }
  func send() async throws { await app.tap(try find("send"), on: visible) }
  func file(_ text: String = "abc", name: String = "a.png", size: Int? = nil) throws -> PickedFile {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data(text.utf8).write(to: url)
    return PickedFile(name: name, type: "image/png", size: size ?? text.utf8.count, url: url)
  }
  func pick(_ file: PickedFile?) throws { app.pick(file, for: try find("photo"), on: visible) }

  let texts = [("note", "hi"), ("tag", "a"), ("tag", "b")].map { name, value in
    "--B\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
  }.joined()
  let photo = "--B\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"%22a.png\"\r\nContent-Type: image/png\r\n\r\nabc\r\n"
  /// The last request, with "B" for the boundary.
  var last: String { server.requests.last!.replacing(/hyper-[0-9A-F-]{36}/, with: "B") }

  @Test func aFormWithAFileInputIsSentAsMultipart() async throws {
    await start(form())
    server.on("POST /send", "", status: 204)
    try await send()
    #expect(last == "POST /send \(texts)--B--\r\n")
    try pick(file(name: "\"a.png"))
    #expect(app.value(of: try find("photo"), on: visible) == "\"a.png")
    try await send()
    #expect(last == "POST /send \(texts)\(photo)--B--\r\n")
    #expect(visible.progress.isEmpty)
  }

  @Test func aFileThatIsTooLargeIsRefusedWithAMessage() async throws {
    await start(form())
    try pick(file(size: 2_500_001))
    #expect(visible.errorMessage == "That file is too large. Choose one of at most 2.5 MB.")
    #expect(visible.files.isEmpty)
    try pick(file(size: 2_500_000))
    #expect(visible.files.count == 1)
    #expect([5_000_000, 1500, 12].map(sizeText) == ["5 MB", "1.5 KB", "12 bytes"])
  }

  @Test func a413HasAMessageOfItsOwnAndKeepsTheForm() async throws {
    await start(form())
    server.on("POST /send", "", status: 413)
    try pick(file())
    try await send()
    #expect(visible.errorMessage == "That is too large to send.")
    #expect(visible.files.count == 1)
  }

  @Test func aFileStaysChosenAfterAnErrorAndARefreshButIsNeverSaved() async throws {
    await start(form())
    server.on("POST /send", form("", "error=\"Blurred\""), status: 422)
    try pick(file())
    try await send()
    #expect(try find("photo")["error"] == "Blurred")
    #expect(app.value(of: try find("photo"), on: visible) == "a.png")
    await app.load(visible)
    #expect(visible.files.count == 1)
    app.enter("newer", into: try find("note"), on: visible)
    let saved = String(decoding: try #require(app.save()), as: UTF8.self)
    #expect(saved.contains("newer") && !saved.contains("a.png"))
    server.on("POST /send", form())
    try await send()
    #expect(visible.files.isEmpty)
  }

  @Test func askingWhileTheFormIsFilledInSendsOnlyTheName() async throws {
    await start(form("trigger=\"change\""))
    server.on("POST /send", "", status: 204)
    try pick(file())
    try await Task.sleep(for: .milliseconds(50))
    #expect(last == "POST /send note=hi&tag=a&tag=b&photo=a.png")
  }

  @Test func anInputCanSaveItsFileByItself() async throws {
    await start("<screen><file-field id=\"photo\" name=\"photo\" post=\"/photo\"/></screen>")
    server.on("POST /photo", "", status: 204)
    try pick(file(name: "\"a.png"))
    try await Task.sleep(for: .milliseconds(50))
    #expect(last == "POST /photo \(photo)--B--\r\n")
  }

  @Test func choosingAFileAsksBeforeItIsLostAndTakingItAwayDoesNot() async throws {
    await start(form("guard=\"Sure?\""))
    try pick(file())
    #expect(app.guardQuestion(closing: [visible]) == "Sure?")
    try pick(nil)
    #expect(app.guardQuestion(closing: [visible]) == nil)
  }

  /// 40 by 20, with red on the left and blue on the right, and as `orientation` says to turn it.
  /// Not on the main actor, where it would hold up the tests that wait.
  nonisolated func image(
    _ type: UTType = .jpeg, name: String, orientation: Int = 1, isClear: Bool = false
  ) async throws -> PickedFile {
    let context = try #require(CGContext(
      data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill([CGRect(x: 0, y: 0, width: 20, height: 20)])
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: isClear ? 0 : 1)
    context.fill([CGRect(x: 20, y: 0, width: 20, height: 20)])
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(
      destination, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return PickedFile(name: name, type: type.preferredMIMEType!, size: try Data(contentsOf: url).count, url: url)
  }

  /// How an image is drawn: its size, and the colors of its first and last pixel.
  nonisolated func look(_ file: PickedFile) async throws -> String {
    let source = try #require(CGImageSourceCreateWithURL(file.url as CFURL, nil))
    let about = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    CGContext(
      data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let colors = [pixels.prefix(4), pixels.suffix(4)].map { $0.last! < 9 ? "clear" : $0.first! > 128 ? "red" : "blue" }
    let turn = about[kCGImagePropertyOrientation] as? Int ?? 1
    return "\(image.width)x\(image.height) \(colors.joined(separator: " ")), turn \(turn), \(UTType(CGImageSourceGetType(source)! as String)!.preferredMIMEType!)"
  }

  @Test func aLargeImageIsMadeSmallerAndStaysTheRightWayUp() async throws {
    let turned = try #require(await image(name: "a.jpeg", orientation: 6).shrunk(to: 10))
    #expect(try await look(turned) == "5x10 red blue, turn 1, image/jpeg")
    #expect([turned.name, turned.type] == ["a.jpeg", "image/jpeg"])
    #expect(turned.size == (try Data(contentsOf: turned.url).count))
    let png = try #require(await image(.png, name: "a.png", isClear: true).shrunk(to: 10))
    #expect(try await look(png) == "10x5 red clear, turn 1, image/png")
    let heic = try #require(await image(.heic, name: "IMG.1.HEIC").shrunk(to: 20))
    #expect(try await look(heic) == "20x10 red blue, turn 1, image/jpeg")
    #expect([heic.name, heic.type] == ["IMG.1.jpg", "image/jpeg"])
    #expect(renamed("photo", from: "image/webp", to: "image/png") == "photo.png")
  }

  @Test func otherFilesAreSentAsTheyAre() async throws {
    #expect(try await image(name: "a.jpg").shrunk(to: 40) == nil)
    #expect(try await file().shrunk(to: 10) == nil)
    await start(form("", "max-pixels=\"10\""))
    for file in [try await image(.gif, name: "a.gif"), try file(), PickedFile(name: "a.pdf", type: "application/pdf", size: 3, url: try file().url)] {
      _ = await app.pick(file, for: try find("photo"), on: visible)?.value
      #expect(visible.files.values.first == file)
    }
  }

  @Test func aFileIsCheckedAndSentOnlyOnceItIsSmaller() async throws {
    await start(form("", "max-pixels=\"10\""))
    server.on("POST /send", "", status: 204)
    let large = try await image(name: "a.heic")
    try pick(PickedFile(name: large.name, type: "image/heic", size: 9_000_000, url: large.url))
    #expect(visible.files.isEmpty)
    try await send()
    #expect(visible.errorMessage == nil)
    #expect(last.contains("filename=\"a.jpg\"\r\nContent-Type: image/jpeg"))
    // One that can't be made smaller is refused, and the form is not sent without it.
    try pick(file(size: 2_500_001))
    try await send()
    #expect(visible.errorMessage == "That file is too large. Choose one of at most 2.5 MB.")
    #expect(server.requests.count == 3)
    // The latest choice counts.
    try pick(await image(name: "b.jpg"))
    try pick(nil)
    try await Task.sleep(for: .milliseconds(100))
    #expect(visible.files.isEmpty)
  }

  @Test func acceptSaysWhichPickersToOffer() {
    #expect(AcceptedTypes(nil).types == [.item])
    #expect(AcceptedTypes(nil).inLibrary == [.image, .movie])
    #expect(AcceptedTypes("image/*, .pdf").types == [.image, .pdf])
    #expect(AcceptedTypes("image/*, .pdf").inLibrary == [.image])
    #expect(AcceptedTypes("application/pdf").inLibrary.isEmpty)
  }

  @Test func aCopyKeepsItsNameAndType() throws {
    let original = FileManager.default.temporaryDirectory.appending(path: "receipt.pdf")
    try Data("abc".utf8).write(to: original)
    let file = try PickedFile(copying: original)
    try FileManager.default.removeItem(at: original)
    #expect([file.name, file.type, "\(file.size)"] == ["receipt.pdf", "application/pdf", "3"])
    #expect(try Data(contentsOf: file.url) == Data("abc".utf8))
  }
}
