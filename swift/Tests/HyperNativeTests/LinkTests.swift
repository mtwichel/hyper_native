import Foundation
import Testing

@testable import HyperNative

/// "Opening an address" in docs/protocol.md. LinkTest.kt, link_test.dart and links.test.ts have the same
/// tests, in the same order.
@MainActor
final class LinkTests {
  static let tabs = "<tab id=\"menu\" title=\"Menu\" href=\"/menu\"/><tab id=\"orders\" title=\"Orders\" href=\"/orders\"/>"
  let server = FakeServer()
  var app: HyperApp!

  init() {
    server.on("GET /", "<app>\(Self.tabs)</app>")
    server.on("GET /menu", "<screen title=\"Menu\"><button id=\"bag\" get=\"/bag\" open=\"sheet\"/></screen>")
    server.on("GET /orders", "<screen title=\"Orders\"/>")
    server.on("GET /orders/7", "<screen title=\"Order 7\"/>")
    server.on("GET /receipts/7?a=b", "<screen title=\"Receipt\" tab=\"orders\"/>")
    server.on("GET /bag", "<screen title=\"Bag\"><button id=\"cancel\" close=\"sheet\"/></screen>")
    server.on("GET /sign-in", "<screen title=\"Sign in\"/>")
    server.on("GET /sign-up", "<screen title=\"Sign up\"/>")
    app = HyperAppTests.app(server)
  }

  /// The selected tab, and what is on its stack and sheets.
  var place: [String] {
    let layer = app.single ?? app.tabs.first { $0.id == app.selectedTab }!.layer
    return [app.selectedTab] + layer.stack.flatMap(\.screens).map(\.title)
  }
  func perform(_ xml: String) async {
    await app.perform(try! Element.parse(Data(xml.utf8)), on: app.visibleScreen!)
  }
  /// The server forgets who is signed in, and gives a way back in.
  func signOut() {
    for path in ["/", "/menu", "/orders", "/orders/7"] { server.on("GET \(path)", "<app href=\"/sign-in\"/>", status: 401) }
  }
  func signIn(_ start: String = "") async {
    server.on("GET /menu", "<screen title=\"Menu\"/>")
    server.on("GET /orders/7", "<screen title=\"Order 7\"/>")
    server.on("POST /sign-in", "<app\(start)>\(Self.tabs)</app>")
    await perform("<button post=\"/sign-in\"/>")
  }

  @Test func aLinkOpensAScreenWhenTheAppWasClosed() async {
    let controller = HyperController()
    controller.open("http://shop.test/orders/7#top")
    controller.attach(app)
    for _ in 0..<20 { await Task.yield() }
    await app.start()
    #expect(place == ["orders", "Orders", "Order 7"])
    #expect(server.requests == ["GET /", "GET /orders/7"])
  }

  @Test func aLinkOpensAScreenInARunningApp() async {
    await app.start()
    await perform("<button get=\"/bag\" open=\"sheet\"/>")
    #expect(await app.open(link: "http://SHOP.test:80/orders/7"))
    #expect(app.selectedTab == "orders")
    #expect(app.visibleScreen?.title == "Order 7")
    // What was open is still there.
    await app.select(tab: "menu").value
    #expect(place == ["menu", "Menu", "Bag"])
    // A path will do, as in a notification. This one is for no tab in particular.
    #expect(await app.open(link: "/sign-up"))
    #expect(place == ["menu", "Menu", "Bag", "Sign up"])
    #expect(await app.open(link: "/menu"))
    #expect(place == ["menu", "Menu"])
    #expect(await app.open(link: "http://shop.test"))
    #expect(place == ["menu", "Menu"])
  }

  @Test func aScreenThatIsAlreadyOpenIsFetchedAgain() async {
    await app.start()
    await app.open(link: "/orders/7")
    server.on("GET /orders/7", "<screen title=\"Order 7, ready\"/>")
    await app.open(link: "/orders/7")
    #expect(app.tabs[1].layer.path.map(\.title) == ["Order 7, ready"])
  }

  @Test func otherServersAreRefused() async {
    await app.start()
    let before = server.requests
    for link in [
      "https://shop.test/menu", "http://shop.test:8080/orders/7", "http://shop.test@evil.test/orders/7",
      "http://user@shop.test/orders/7", "http://user:word@shop.test/orders/7", "http://shop.test.evil.test/orders/7",
      "http://evilshop.test/orders/7", "http://www.shop.test/orders/7", "//evil.test/orders/7", "http:///orders/7",
      "shop://shop.test/orders/7", "javascript:alert(1)", "file:///orders/7", "mailto:a@shop.test",
    ] {
      #expect(await app.open(link: link) == false, "\(link)")
    }
    #expect(server.requests == before)
    #expect(place == ["menu", "Menu"])
  }

  @Test func aLinkWaitsUntilTheUserHasSignedIn() async {
    signOut()
    await app.open(link: "/orders/7")
    await app.start()
    #expect(place == ["", "Sign in"])
    // The system may end the app meanwhile, such as while the user looks for a code in their mail.
    let saved = app.save()
    app = HyperAppTests.app(server)
    await app.start(restoring: saved)
    #expect(place == ["", "Sign in"])
    await signIn(" start=\"/sign-up\"")
    #expect(app.visibleScreen?.title == "Order 7")
    #expect(app.selectedTab == "orders")
  }

  @Test func aLinkWaitsInARunningAppToo() async {
    await app.start()
    signOut()
    await app.open(link: "/orders/7")
    #expect(place == ["", "Sign in"])
    await signIn()
    #expect(app.visibleScreen?.title == "Order 7")
    // Only once.
    await signIn()
    #expect(place == ["menu", "Menu"])
  }

  @Test func aPublicAddressIsShownAndThenDone() async {
    signOut()
    await app.open(link: "/sign-up")
    await app.start()
    #expect(app.visibleScreen?.title == "Sign up")
    await signIn()
    #expect(place == ["menu", "Menu"])
  }

  @Test func theServerCanNameAStart() async {
    signOut()
    await app.start()
    await signIn(" start=\"/orders/7\"")
    #expect(app.selectedTab == "orders")
    #expect(app.visibleScreen?.title == "Order 7")
  }

  @Test func aScreenSaysWhichTabItBelongsTo() async {
    await app.start()
    await app.open(link: "/receipts/7?a=b")
    #expect(app.selectedTab == "orders")
    #expect(app.visibleScreen?.title == "Receipt")
    #expect(app.tabs[0].layer.path.isEmpty)
    // Not when the user got there by themselves.
    await app.select(tab: "menu").value
    await perform("<item get=\"/receipts/7?a=b\"/>")
    #expect(place == ["menu", "Menu", "Receipt"])
  }

  @Test func aSheetThatWasOpenedByItsAddressClosesAsAScreen() async {
    await app.start()
    await app.open(link: "/bag")
    let saved = app.save()
    app = HyperAppTests.app(server)
    await app.start(restoring: saved)
    #expect(place.last == "Bag")
    await perform("<button close=\"sheet\"/>")
    #expect(place == ["menu", "Menu"])
  }

  @Test func aLinkOpensOnTopOfWhatIsRestored() async {
    await app.start()
    await perform("<item get=\"/bag\"/>")
    let saved = app.save()
    app = HyperAppTests.app(server)
    await app.open(link: "/sign-up")
    await app.start(restoring: saved)
    #expect(place == ["menu", "Menu", "Bag", "Sign up"])
  }

  @Test func anAddressThatLeadsNowhereDoesNotComeBack() async {
    await app.start()
    await app.open(link: "/nothing")
    await signIn()
    #expect(place == ["menu", "Menu"])
  }
}
