import Foundation
import Testing

@testable import HyperNative

@MainActor
struct SignInTests {
  private let server = FakeServer()
  private static let page = "https://id.test/authorize?client_id=1&state=s1&code_challenge=x"

  @MainActor final class Browser {
    var opened: [String] = []
    var result: SignIn.Result = .failed
  }

  private func start(_ browser: Browser) async -> HyperApp {
    server.on("GET /", "<app href=\"/sign-in\"/>", status: 401)
    server.on(
      "GET /sign-in",
      """
      <screen title="Sign in"><button id="go" post="/start"/>
      <button id="direct" get="\(Self.page.replacing("&", with: "&amp;"))" open="auth" callback="/callback"/></screen>
      """)
    server.on("POST /start", "", status: 204, headers: ["Nav-Open": "auth /callback \(Self.page)"])
    server.on("GET /callback?code=c&state=s1", "<app href=\"/home\"/>", headers: ["Nav-Message": "success Welcome"])
    server.on("GET /callback?cancelled=true", "", status: 204, headers: ["Nav-Message": "Cancelled"])
    server.on("GET /home", "<screen title=\"Home\"/>")
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: [],
      cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true },
      signIn: {
        browser.opened.append($0.absoluteString)
        return browser.result
      })
    await app.start()
    return app
  }

  private func tap(_ id: String, _ app: HyperApp) async throws {
    let screen = app.visibleScreen!
    await app.tap(screen.content!.first { $0.id == id }!, on: screen)
    try await Task.sleep(for: .milliseconds(30))
  }

  @Test(arguments: ["go", "direct"]) func theWayBackAsksForTheCallback(id: String) async throws {
    let browser = Browser()
    browser.result = .returned(URL(string: "com.example.app:/sign-in?code=c&state=s1#_")!)
    let app = await start(browser)
    try await tap(id, app)
    // The last of four requests can take longer than `tap` waits.
    for _ in 0..<200 where app.visibleScreen?.title != "Home" { try await Task.sleep(for: .milliseconds(10)) }
    #expect(browser.opened == [Self.page])
    #expect(server.requests.suffix(2) == ["GET /callback?code=c&state=s1", "GET /home"])
    #expect(app.visibleScreen?.title == "Home")
    #expect(app.message?.text == "Welcome")
  }

  @Test(arguments: ["x:/?code=evil&state=s2", "x:/?code=evil", "x:/", "x:/?state=s2&state=s1", "x:/?code=evil#state=s1"])
  func someoneElsesCallbackIsRefusedWithoutARequest(address: String) async throws {
    let browser = Browser()
    browser.result = .returned(URL(string: address)!)
    let app = await start(browser)
    try await tap("go", app)
    #expect(server.requests.last == "POST /start")
    #expect(app.message?.text == "Signing in didn't work. Please try again.")
    #expect(app.visibleScreen?.title == "Sign in")
  }

  @Test func theServerHearsOfACancelledOne() async throws {
    let browser = Browser()
    browser.result = .cancelled
    let app = await start(browser)
    try await tap("go", app)
    #expect(server.requests.last == "GET /callback?cancelled=true")
    #expect(app.visibleScreen?.title == "Sign in")
    #expect(app.message?.text == "Cancelled")
    server.on("GET /callback?cancelled=true", "", status: 404)
    try await tap("go", app)
    #expect(app.visibleScreen?.errorMessage == nil)
  }

  @Test func aPageThatCannotBeOpenedSaysSo() async throws {
    let app = await start(Browser())
    try await tap("go", app)
    #expect(server.requests.last == "POST /start")
    #expect(app.message?.text == "Couldn't open the page to sign in.")
  }

  @Test(arguments: [
    "auth /callback https://id.test/authorize", "auth https://evil.test/callback https://id.test/?state=1",
    "auth /callback javascript:alert(1)//?state=1", "auth /callback mailto:a@b.test?state=1", "auth /callback",
  ])
  func whatIsNotAPageForSigningInDoesNotOpen(open: String) async throws {
    let browser = Browser()
    let app = await start(browser)
    server.on("POST /start", "", status: 204, headers: ["Nav-Open": open])
    try await tap("go", app)
    #expect(browser.opened.isEmpty)
  }
}
