import Foundation
import Testing

@testable import HyperNative

@MainActor
struct MessageTests {
  let server = FakeServer()
  let app: HyperApp

  init() async {
    app = HyperAppTests.app(server)
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\"><button id=\"open\" get=\"/sheet\" open=\"sheet\"/></screen>")
    server.on("GET /sheet", "<screen title=\"Sheet\"><button id=\"send\" post=\"/send\"/></screen>")
    server.on("GET /done", "<screen title=\"Done\"/>")
    await app.start()
  }

  private func tap(_ id: String) async {
    let screen = app.visibleScreen!
    await app.tap(screen.content!.first { $0.id == id }!, on: screen)
  }

  @Test func aMessageHasTextInAnyScriptAndMaybeATone() {
    let message = Message(header: "success Caf%C3%A9%20%F0%9F%8E%89%0A100%25+")
    #expect(message?.text == "Café 🎉\n100%+")
    #expect(message?.tone == .success)
    #expect(Message(header: "Invitation%20sent")?.text == "Invitation sent")
    #expect(Message(header: "Invitation%20sent")?.tone == nil)
    #expect(Message(header: "success")?.text == "success")
    #expect(Message(header: "50% off")?.text == "50% off")
    #expect(Message(header: nil) == nil)
    #expect(Message(header: " ") == nil)
  }

  @Test func aMessageOutlivesItsSheetAndTheNextScreen() async {
    server.on(
      "POST /send", "", status: 204,
      headers: ["Nav-Close": "sheet", "Nav-Open": "push /done", "Nav-Message": "success Invitation%20sent"])
    await tap("open")
    await tap("send")
    #expect(app.visibleScreen?.title == "Done")
    #expect(app.message?.text == "Invitation sent")
    app.finish(app.message!)
    #expect(app.message == nil)
  }

  @Test func aRefusalWithoutMarkupShowsItsMessage() async {
    server.on("POST /send", "", status: 409, headers: ["Nav-Message": "danger Already%20invited"])
    await tap("open")
    await tap("send")
    #expect(app.message?.text == "Already invited")
    #expect(app.message?.tone == .danger)
    #expect(app.visibleScreen?.errorMessage == nil)
  }

  @Test func navigationWorksOnAnErrorStatus() async {
    server.on("POST /send", "", status: 410, headers: ["Nav-Close": "sheet", "Nav-Open": "push /done"])
    await tap("open")
    await tap("send")
    #expect(app.visibleScreen?.title == "Done")
    #expect(app.single?.presented == nil)
  }

  @Test func aMessageGoesAlongWithANewApp() async {
    server.on("POST /send", "<app href=\"/done\"/>", headers: ["Nav-Message": "Welcome"])
    await tap("open")
    await tap("send")
    #expect(app.visibleScreen?.title == "Done")
    #expect(app.message?.text == "Welcome")
  }

  @Test func aQuestionCanHaveATitleAMessageAndANamedButton() async throws {
    func question(_ attributes: String) throws -> Question? {
      try Element.parse(Data("<button label=\"Remove\" \(attributes)/>".utf8)).question
    }
    let full = try #require(try question("confirm-title=\"Sure?\" confirm=\"It is gone.\" confirm-label=\"Yes\""))
    #expect((full.title, full.message, full.button) == ("Sure?", "It is gone.", "Yes"))
    let short = try #require(try question("confirm=\"Sure?\""))
    #expect((short.title, short.message, short.button) == ("Sure?", nil, "Remove"))
    let titled = try #require(try question("confirm-title=\"Sure?\""))
    #expect((titled.title, titled.message) == ("Sure?", nil))
    #expect(try question("") == nil)
  }
}
