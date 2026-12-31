import Foundation
import Testing

@testable import HyperNative

/// The same rules as forms.test.ts, FormTest.kt and forms_test.dart.
@MainActor
final class FormTests {
  let server = FakeServer()
  var app: HyperApp!

  /// An app with one screen.
  func start(_ screen: String, shell: String = "<app href=\"/form\"/>") async {
    server.on("GET /", shell)
    server.on("GET /form", screen)
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: ["text-field": { _ in "" }, "toggle": { _ in "false" }, "hidden": { _ in "" }, "multi-picker": { _ in "" }],
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
    await app.start()
  }

  var visible: Screen { app.visibleScreen! }
  func find(_ id: String) throws -> Element { try #require(visible.content?.first { $0.id == id }) }
  func named(_ name: String) throws -> Element { try #require(visible.content?.first { $0["name"] == name }) }
  func tap(_ id: String) async throws { await app.tap(try find(id), on: visible) }

  func enter(_ value: String, _ name: String, delay: Duration = .zero) throws {
    app.enter(value, into: try named(name), on: visible, delay: delay)
  }
  func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

  @Test func aHiddenValueIsSentAndAnUpdateCanChangeIt() async throws {
    await start(
      """
      <screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list>
      <button id="save" submit=""/></form></screen>
      """)
    server.on("POST /save", "<update target=\"#version\" value=\"8\"/>")
    try await tap("save")
    try await tap("save")
    #expect(server.requests.dropFirst(2) == ["POST /save version=7&name=", "POST /save version=8&name="])
    #expect(!String(decoding: try #require(app.save()), as: UTF8.self).contains("version"))
  }

  @Test func aClosedSectionIsSentWithItsForm() async throws {
    await start(
      """
      <screen><form post="/save"><list><section header="More" collapsible="true"><text-field name="note" value="1"/>
      <hidden name="id" value="7"/></section></list><button id="save" submit=""/></form></screen>
      """)
    let section = try #require(visible.content?.first { $0.tag == "section" })
    #expect(!visible.sections.isOpen(section))
    try await tap("save")
    visible.sections.toggle(section)
    try enter("2", "note")
    visible.sections.toggle(section)
    #expect(!visible.sections.isOpen(section))
    try await tap("save")
    #expect(server.requests.dropFirst(2) == ["POST /save note=1&id=7", "POST /save note=2&id=7"])
  }

  @Test func anInputCanSendItsWholeForm() async throws {
    await start(
      """
      <screen><form post="/save"><hidden name="id" value="7"/><text-field name="start" get="/times" include="form" target="#end"/>
      <text-field name="title"/></form><text id="end"/></screen>
      """)
    server.on("GET /times?id=7&start=9&title=Tea", "<text id=\"end\">10</text>")
    try enter("Tea", "title")
    try enter("9", "start")
    try await wait(50)
    #expect(server.requests.last == "GET /times?id=7&start=9&title=Tea")
    #expect(try find("end").text == "10")
  }

  @Test func aFormAsksWhenAnInputChangesOnceTheTypingPauses() async throws {
    await start(
      """
      <screen><form post="/price" trigger="change" target="#price"><text-field name="a"/><text-field name="b"/></form>
      <text id="price"/></screen>
      """)
    server.on("POST /price", "<text id=\"price\">3</text>")
    try enter("1", "a", delay: .milliseconds(30))
    try enter("2", "b", delay: .milliseconds(30))
    try await wait(120)
    #expect(server.requests.dropFirst(2) == ["POST /price a=1&b=2"])
    #expect(try find("price").text == "3")
  }

  @Test func anAnswerKeepsWhatWasTypedWhileItWasOnItsWay() async throws {
    await start(
      """
      <screen><form id="f"><text-field name="a" post="/calc" include="form" target="#f"/><text-field name="b"/>
      <text-field name="p" kind="password"/></form></screen>
      """)
    server.on(
      "POST /calc",
      """
      <form id="f"><text-field name="a" value="10"/><text-field name="b" value="old"/><text-field name="p" kind="password"/></form>
      """)
    server.during("POST /calc") { try? self.enter("new", "b") }
    try enter("secret", "p")
    try enter("1", "a")
    try await wait(50)
    #expect(try ["a", "b", "p"].map { app.value(of: try named($0), on: visible) } == ["10", "new", "secret"])
  }

  @Test func aChangeIsSentEvenIfAnAnswerReplacedItsFormMeanwhile() async throws {
    await start(
      """
      <screen><form post="/price" trigger="change" target="this"><text-field name="a"/><text-field name="b"/></form></screen>
      """)
    server.on(
      "POST /price",
      """
      <form post="/price" trigger="change" target="this"><text-field name="a" value="1"/><text-field name="b"/></form>
      """)
    server.during("POST /price") { try? self.enter("2", "b", delay: .milliseconds(30)) }
    try enter("1", "a")
    try await wait(150)
    #expect(server.requests.last == "POST /price a=1&b=2")
    #expect(server.requests.count == 4)
  }

  @Test func aSubmitButtonCanHaveItsOwnAddress() async throws {
    await start(
      """
      <screen><form id="order" post="/price" trigger="change" target="#price"><text-field name="a"/></form>
      <text id="price"/><button id="buy" submit="order" post="/orders" target="this"/></screen>
      """)
    server.on("POST /orders", "<text id=\"buy\">Thanks</text>")
    try enter("1", "a", delay: .milliseconds(30))
    try await tap("buy")
    try await wait(80)
    #expect(server.requests.dropFirst(2) == ["POST /orders a=1"])
    #expect(try find("buy").text == "Thanks")
  }

  // MARK: Unsaved changes

  /// A sheet with a guarded form, over the first screen.
  func openGuarded() async throws {
    await start("""
      <screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>
      """)
    server.on("GET /edit", """
      <screen title="Edit"><button id="cancel" close="sheet"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><hidden name="v" value="1"/><text-field name="a" value="x"/></form>
      <button id="save" submit="f"/></screen>
      """)
    server.on("GET /more", "<screen title=\"More\"/>")
    try await tap("edit")
  }
  var question: String? { visible.confirming?["confirm"] }
  func closeSheet() async { await app.dismiss(over: app.single!).value }
  func agree() async throws { await app.perform(try #require(visible.confirming), on: visible) }

  @Test func aFormWithChangesAsksBeforeItIsClosed() async throws {
    try await openGuarded()
    try enter("y", "a")
    try await tap("cancel")
    #expect(question == "Discard changes?")
    #expect(visible.title == "Edit")
    visible.confirming = nil
    // Also from a screen on top of it.
    try await tap("more")
    await closeSheet()
    #expect(question == "Discard changes?")
    try await agree()
    #expect(visible.title == "Home")
  }

  @Test func goingBackInAStackAsksToo() async throws {
    try await openGuarded()
    server.on("GET /more", """
      <screen title="More"><form guard="Sure?"><text-field name="b"/></form></screen>
      """)
    try await tap("more")
    try enter("y", "b")
    await app.setPath([], of: app.single!.presented!).value
    #expect(question == "Sure?")
    try await agree()
    #expect(visible.title == "Edit")
  }

  @Test func aLinkAsksIfItClosesAFormAndNotIfItOpensOnTop() async throws {
    try await openGuarded()
    try enter("y", "a")
    await app.open(link: "/more")
    #expect(visible.title == "More" && question == nil)
    let before = server.requests.count
    await app.open(link: "/form")
    #expect(visible.title == "More" && question == "Discard changes?")
    #expect(server.requests.count == before)
    try await agree()
    #expect(visible.title == "Home")
    #expect(server.requests.dropFirst(before) == ["GET /form"])
  }

  @Test func anotherTabAndWhatTheServerOpensLoseNothingAndAskNothing() async throws {
    await start("<screen title=\"Form\"><form guard=\"Sure?\"><text-field name=\"a\"/></form></screen>", shell: "<app><tab id=\"form\" href=\"/form\"/><tab id=\"more\" href=\"/more\"/></app>")
    server.on("GET /more", "<screen title=\"More\"/>")
    try enter("y", "a")
    await app.select(tab: "more").value
    #expect(visible.title == "More" && question == nil)
    await app.select(tab: "form").value
    #expect(app.value(of: try named("a"), on: visible) == "y")
    server.on("POST /go", "", status: 204, headers: ["Nav-Open": "sheet /more"])
    await app.perform(try Element.parse(Data("<button post=\"/go\"/>".utf8)), on: visible)
    #expect(visible.title == "More" && question == nil)
  }

  @Test func nothingIsAskedIfNothingWasChangedOrWithoutAGuard() async throws {
    try await openGuarded()
    try enter("y", "a")
    try enter("x", "a")
    await closeSheet()
    #expect(visible.title == "Home")
    server.on("GET /edit", """
      <screen title="Edit"><form><text-field name="a"/></form></screen>
      """)
    try await tap("edit")
    try enter("y", "a")
    await closeSheet()
    #expect(visible.title == "Home")
  }

  @Test func theServerClosesAGuardedFormWithoutAQuestion() async throws {
    try await openGuarded()
    server.on("POST /save", "", status: 204, headers: ["Nav-Close": "sheet"])
    try enter("y", "a")
    try await tap("save")
    #expect(visible.title == "Home")
    #expect(question == nil)
  }

  @Test func changesStayUnsavedAfterAnErrorAndNotAfterASuccess() async throws {
    try await openGuarded()
    server.on("POST /save", """
      <screen title="Edit"><form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="y" error="No"/></form>
      <button id="save" submit="f"/></screen>
      """, status: 422)
    try enter("y", "a")
    try await tap("save")
    #expect(try named("a")["error"] == "No")
    await closeSheet()
    #expect(question == "Discard changes?")
    visible.confirming = nil
    server.on("POST /save", "", status: 204)
    try await tap("save")
    await closeSheet()
    #expect(visible.title == "Home")
  }

  /// A sheet with a guarded form, and controls that have the server close it.
  func openDraft() async throws {
    await start("""
      <screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>
      """)
    server.on("GET /edit", """
      <screen title="Edit"><button id="drop" delete="/draft" guard="sheet"/><button id="plain" delete="/draft"/>
      <button id="sure" delete="/draft" guard="sheet" confirm="Really?"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="x"/><button id="save" submit="" delete="/draft" guard="sheet"/></form></screen>
      """)
    server.on("GET /more", """
      <screen title="More"><button id="here" delete="/draft" guard="screen"/><button id="all" delete="/draft" guard="sheet"/></screen>
      """)
    server.on("DELETE /draft", "", status: 204, headers: ["Nav-Close": "sheet"])
    try await tap("edit")
  }

  @Test func aControlWithAGuardAsksBeforeItsRequestAndOnlyOnce() async throws {
    try await openDraft()
    try enter("y", "a")
    let before = server.requests.count
    try await tap("drop")
    #expect(question == "Discard changes?" && server.requests.count == before)
    // The user stays, and then does not.
    visible.confirming = nil
    #expect(app.value(of: try named("a"), on: visible) == "y")
    try await tap("drop")
    try await agree()
    #expect(visible.title == "Home" && question == nil)
    #expect(server.requests.dropFirst(before) == ["DELETE /draft"])
  }

  @Test func aControlWithAGuardAsksNothingIfNothingWasChangedOrIfItSubmitsTheForm() async throws {
    try await openDraft()
    try await tap("drop")
    #expect(visible.title == "Home" && question == nil)
    for id in ["save", "plain"] {
      try await tap("edit")
      try enter("y", "a")
      try await tap(id)
      #expect(visible.title == "Home" && question == nil)
    }
  }

  @Test func aControlWithAGuardCountsWhatItMayCloseAndAsksItsOwnQuestionInstead() async throws {
    try await openDraft()
    try enter("y", "a")
    try await tap("sure")
    #expect(question == "Really?")
    visible.confirming = nil
    try await tap("more")
    try await tap("all")
    #expect(question == "Discard changes?")
    visible.confirming = nil
    try await tap("here")
    #expect(visible.title == "Home" && question == nil)
  }

  @Test func changesStayGuardedIfTheRequestAfterTheQuestionFails() async throws {
    try await openDraft()
    server.on("DELETE /draft", "", status: 500)
    try enter("y", "a")
    try await tap("drop")
    try await agree()
    #expect(visible.title == "Edit")
    #expect(app.value(of: try named("a"), on: visible) == "y")
    visible.confirming = nil
    await closeSheet()
    #expect(question == "Discard changes?")
  }

  // MARK: Suggestions with a request

  static let address = """
    <screen><form><text-field name="street" get="/find" target="this" swap="inner"/>
    <text-field id="city" name="city"/><text-field id="state" name="state"/><text-field name="note"/></form></screen>
    """

  /// Types into the street, and then chooses the second suggestion.
  func chooseStreet() async throws {
    server.on("GET /find?street=ma", """
      <response><option value="Main St" label="Main St, Ames" get="/places/1"/><option value="Main St" label="Main St, Boise" get="/places/2"/></response>
      """)
    server.on("GET /places/2", """
      <response><update target="#city" value="Boise"/><update target="#state" value="ID"/></response>
      """)
    try enter("ma", "street")
    try await wait(50)
    try choose("Main St", label: "Main St, Boise")
  }
  func choose(_ value: String, label: String) throws {
    app.choose(Option(value: value, label: label), for: try named("street"), on: visible)
  }
  func values(_ names: String...) throws -> [String] { try names.map { app.value(of: try named($0), on: visible) } }

  @Test func aSuggestionWithARequestShowsItsValueAtOnceAndItsAnswerFillsInOtherInputs() async throws {
    await start(Self.address)
    try enter("Old", "city")
    try enter("Ring twice", "note")
    try await chooseStreet()
    #expect(try values("street", "city") == ["Main St", "Old"])
    try await wait(50)
    #expect(server.requests.dropFirst(3) == ["GET /places/2"])
    #expect(try values("street", "city", "state", "note") == ["Main St", "Boise", "ID", "Ring twice"])
  }

  @Test func theAnswerToASuggestionKeepsWhatWasTypedWhileItWasOnItsWay() async throws {
    await start(Self.address)
    server.during("GET /places/2") { try? self.enter("New", "city") }
    try await chooseStreet()
    try await wait(50)
    #expect(try values("street", "city", "state") == ["Main St", "New", "ID"])
  }

  @Test func anotherSuggestionTakesThePlaceOfTheLastOneAndSendsNothingWithoutARequest() async throws {
    await start("""
      <screen><form><text-field name="street"><option value="A" label="A" post="/a" include="form"/><option value="B" label="B"/></text-field>
      <text-field id="city" name="city"/></form></screen>
      """)
    server.on("POST /a", "<update target=\"#city\" value=\"Ames\"/>")
    server.during("POST /a") { try? self.choose("B", label: "B") }
    try choose("A", label: "A")
    try await wait(80)
    #expect(server.requests.dropFirst(2) == ["POST /a street=A&city="])
    #expect(try values("street", "city") == ["B", ""])
  }

  @Test func anUpdateWithAValueReplacesWhatWasTypedAndAnyOtherKeepsIt() async throws {
    await start("""
      <screen><button id="go" post="/go"/><text-field id="a" name="a"/><text-field id="b" name="b"/><text-field id="c" name="c"/></screen>
      """)
    server.on("POST /go", """
      <response><update target="#a" value="10"/><update target="#b" error="No"/><update target="#c" value=""/></response>
      """)
    for name in ["a", "b", "c"] { try enter("1", name) }
    try await tap("go")
    #expect(try values("a", "b", "c") == ["10", "1", ""])
  }

  @Test func aMultiPickerWithAMarkerSaysThatItWasSentAlsoWhenNothingIsChosen() async throws {
    await start("""
      <screen><form id="f" post="/send"><multi-picker name="x" value="oat" marker="x-sent"/></form><button id="send" submit="f"/>
      <multi-picker name="y" value="a" marker="y-sent" post="/save"/></screen>
      """)
    try await tap("send")
    try enter("", "x")
    try enter("", "y")
    try await wait(50)
    try await tap("send")
    #expect(server.requests.dropFirst(2) == ["POST /send x-sent=true&x=oat", "POST /save y-sent=true", "POST /send x-sent=true"])
  }
}
