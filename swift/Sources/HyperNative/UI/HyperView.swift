#if os(iOS) || os(macOS)
  import SwiftUI

  extension EnvironmentValues {
    @Entry var registry: Registry?
    var words: Words { registry?.words ?? Words() }
  }

  /// A whole app, driven by the server at a URL.
  public struct HyperView: View {
    private let ownRegistry: Registry
    private let controller: HyperController?
    @State private var app: HyperApp
    /// Outlives the process, so the user returns to the same place after iOS ends the app.
    @SceneStorage private var saved: Data?
    #if os(iOS)
      @Environment(\.scenePhase) private var phase
    #else
      @Environment(\.controlActiveState) private var windowState
    #endif
    @State private var leftAt: ContinuousClock.Instant?

    /// `theme` sets colors and fonts. The server can replace its colors. `token` is for signing in with a library such as Firebase or Supabase. Cookies need nothing.
    ///
    /// `words` is what the client itself says, such as that the server can't be reached. It is in English unless you change it.
    ///
    /// `push` is for notifications: it returns the device's token, and may ask for permission only when `mayAsk` is true.
    /// `controller` opens links from outside the app.
    ///
    /// `onEvent` is told when a screen shows, a control is used and a request fails, for the app's own analytics.
    /// Values of forms are never in it.
    ///
    /// `schemes` is what `open="browser"` may open besides `http` and `https`, such as `["mailto", "webcal"]`.
    ///
    /// `reminders` lets the server have the device remind the user, for which the app has to hand over taps on them.
    ///
    /// `authScheme` is where a page that `open="auth"` opened comes back to, by default the app's bundle ID.
    public init(
      url: URL, registry: Registry, theme: Theme = Theme(), words: Words = Words(),
      token: BearerToken? = nil, push: PushToken? = nil, controller: HyperController? = nil, onEvent: OnEvent? = nil,
      transport: any Transport = HTTPTransport(), schemes: Set<String> = [], reminders: Bool = false,
      authScheme: String = Bundle.main.bundleIdentifier ?? ""
    ) {
      var registry = registry
      registry.theme = theme
      registry.words = words
      ownRegistry = registry
      self.controller = controller
      _saved = SceneStorage("HyperNative \(url.absoluteString)")
      let session = SignInSession(scheme: authScheme)
      _app = State(
        initialValue: HyperApp(
          home: url, transport: transport, inputs: registry.inputs, catalogs: registry.catalogs,
          device: { .current }, token: token, push: push, onEvent: onEvent, cache: .shared(for: url), schemes: schemes,
          openExternally: { await Outside.open($0) },
          share: Outside.share, copy: Outside.copy,
          signIn: session.run, signal: Signals(sounds: registry.sounds).give,
          locate: Locator().locate, reminders: reminders ? SystemReminders() : nil))
      app.components = Set(registry.components.keys)
    }

    /// With the server's colors in its theme.
    private var registry: Registry {
      var registry = ownRegistry
      registry.theme = registry.theme.merging(app.theme)
      return registry
    }

    public var body: some View {
      let registry = registry
      // The app outlives this view, whose words may be new.
      let _ = app.words = registry.words
      Group {
        if let layer = app.single {
          LayerView(layer: layer)
        } else if !app.tabs.isEmpty {
          tabs
        } else if let message = app.shellError {
          LoadFailure(message: message) { await app.start() }
        } else {
          ProgressView()
        }
      }
      .modifier(AccessoryOverlay(app: app))
      .modifier(MessageTimer(app: app))
      .pageBackground(registry.theme.background)
      .tinted(registry.theme.accent)
      .environment(app)
      .environment(\.registry, registry)
      .onAppear { controller?.attach(app) }
      .task { if app.tabs.isEmpty, app.single == nil { await app.start(restoring: saved) } }
      #if os(iOS)
        .onChange(of: phase) {
          if phase != .active { saved = app.save() }
          if phase == .background { leftAt = .now }
          if phase == .active { controller?.attach(app) }
          if phase == .active { comeBack() }
        }
      #else
        .background { Shortcuts(app: app) }
        // The phase says nothing of the user going to another app.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
          saved = app.save()
          leftAt = .now
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in comeBack() }
        // When the app quits it is too late.
        .onChange(of: app.visibleScreen) { saved = app.save() }
        // Links go to the window that was used last.
        .onChange(of: windowState) { if windowState == .key { controller?.attach(app) } }
      #endif
    }

    private func comeBack() {
      guard let leftAt else { return }
      self.leftAt = nil
      Task { await app.comeBack(after: .now - leftAt) }
    }

    private var tabs: some View {
      TabView(
        selection: Binding {
          app.selectedTab
        } set: { tab in
          app.select(tab: tab)
        }
      ) {
        ForEach(app.tabs) { tab in
          Tab(
            tab.element["title"] ?? "",
            systemImage: registry.icons[tab.element["icon"] ?? ""] ?? "questionmark.square.dashed",
            value: tab.id
          ) {
            LayerView(layer: tab.layer, opensSheets: Self.tabsOpenSheets)
          }
          .badge(tab.element["badge"].map { Text($0) })
        }
      }
      // Tabs on iPhone, and tabs that can turn into a sidebar on iPad.
      .tabViewStyle(.sidebarAdaptable)
      .modifier(Sheets(layer: Self.tabsOpenSheets ? nil : app.tabs.first { $0.id == app.selectedTab }?.layer))
    }

    /// On the Mac, SwiftUI opens no sheet from a stack in a tab view with a sidebar once the stack has
    /// more than one screen. The tab view itself can.
    private static var tabsOpenSheets: Bool {
      #if os(iOS)
        true
      #else
        false
      #endif
    }
  }

#if os(macOS)
  /// What a pull and a swipe do on iOS.
  private struct Shortcuts: View {
    let app: HyperApp
    @Environment(\.words) private var words

    var body: some View {
      Group {
        Button(words.reload) {
          if let screen = app.visibleScreen { Task { await app.load(screen) } }
        }
        .keyboardShortcut("r")
        Button(words.back) {
          if let screen = app.visibleScreen { app.pop(screen) }
        }
        .keyboardShortcut("[")
      }
      .opacity(0)
      .accessibilityHidden(true)
    }
  }
#endif

  struct LayerView: View {
    let layer: Layer
    var opensSheets = true
    @Environment(HyperApp.self) private var app

    var body: some View {
      // Drawn again when the app has refused to go back.
      let _ = layer.refusals
      NavigationStack(
        path: Binding {
          layer.path
        } set: { path in
          app.setPath(path, of: layer)
        }
      ) {
        ScreenView(screen: layer.root)
          .navigationDestination(for: Screen.self) { ScreenView(screen: $0, isPushed: true) }
      }
      .modifier(Sheets(layer: opensSheets ? layer : nil))
    }
  }

  /// Opens what is on top of a layer.
  private struct Sheets: ViewModifier {
    let layer: Layer?
    @Environment(HyperApp.self) private var app

    func body(content: Content) -> some View {
      #if os(iOS)
        content
          .sheet(item: presented { $0 == .sheet }) { sheet($0).modifier(GuardedSheet(layer: $0)) }
          .fullScreenCover(item: presented { $0 == .cover }) { sheet($0) }
      #else
        // Nothing covers a whole window on the Mac.
        content.sheet(item: presented { _ in true }) { sheet($0).sheetSize() }
      #endif
    }

    private func sheet(_ layer: Layer) -> some View {
      LayerView(layer: layer).environment(\.accessoryPlace, nil)
    }

    private func presented(_ matches: @escaping (Layer.Style) -> Bool) -> Binding<Layer?> {
      Binding {
        layer?.presented.flatMap { matches($0.style) ? $0 : nil }
      } set: { new in
        // SwiftUI may also write this after the server has already opened another sheet.
        if new == nil, let layer, let presented = layer.presented, matches(presented.style) { app.dismiss(over: layer) }
      }
    }
  }

  struct LoadFailure: View {
    let message: String
    let retry: () async -> Void
    @Environment(\.registry) private var registry
    @Environment(\.words) private var words

    var body: some View {
      ContentUnavailableView {
        Label(words.loadFailed, systemImage: "wifi.exclamationmark").bodyFont(.title2, weight: .bold)
      } description: {
        Text(message).bodyFont(.subheadline)
      } actions: {
        Button { Task { await retry() } } label: { Text(words.retry).colored(registry?.theme.onAccent) }
          .buttonStyle(.borderedProminent)
          .buttonShape(registry?.theme.buttonShape)
      }
    }
  }
#endif
