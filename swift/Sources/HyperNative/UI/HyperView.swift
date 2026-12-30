#if os(iOS)
  import SwiftUI

  extension EnvironmentValues {
    @Entry var registry: Registry?
  }

  /// A whole app, driven by the server at a URL.
  public struct HyperView: View {
    private let registry: Registry
    private let controller: HyperController?
    @State private var app: HyperApp
    /// Outlives the process, so the user returns to the same place after iOS ends the app.
    @SceneStorage private var saved: Data?
    @Environment(\.scenePhase) private var phase
    @State private var leftAt: ContinuousClock.Instant?

    /// `theme` sets colors and the title font. `token` is for signing in with a library such as Firebase or Supabase. Cookies need nothing.
    ///
    /// `push` is for notifications: it returns the device's token, and may ask for permission only when `mayAsk` is true.
    /// `controller` opens links from outside the app.
    ///
    /// `schemes` is what `open="browser"` may open besides `http` and `https`, such as `["mailto", "webcal"]`.
    ///
    /// `authScheme` is where a page that `open="auth"` opened comes back to, by default the app's bundle ID.
    public init(
      url: URL, registry: Registry, theme: Theme = Theme(), token: BearerToken? = nil, push: PushToken? = nil,
      controller: HyperController? = nil,
      transport: any Transport = HTTPTransport(), schemes: Set<String> = [],
      authScheme: String = Bundle.main.bundleIdentifier ?? ""
    ) {
      var registry = registry
      registry.theme = theme
      self.registry = registry
      self.controller = controller
      _saved = SceneStorage("HyperNative \(url.absoluteString)")
      let session = SignInSession(scheme: authScheme)
      _app = State(
        initialValue: HyperApp(
          home: url, transport: transport, inputs: registry.inputs, catalogs: registry.catalogs,
          device: { .current }, token: token, push: push, cache: .shared(for: url), schemes: schemes,
          openExternally: { await UIApplication.shared.open($0) },
          share: Outside.share, copy: { UIPasteboard.general.string = $0 },
          signIn: session.run))
    }

    public var body: some View {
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
      .modifier(MessageTimer(app: app))
      .pageBackground(registry.theme.background)
      .tinted(registry.theme.accent)
      .environment(app)
      .environment(\.registry, registry)
      .onAppear { controller?.attach(app) }
      .task { if app.tabs.isEmpty, app.single == nil { await app.start(restoring: saved) } }
      .onChange(of: phase) {
        if phase != .active { saved = app.save() }
        if phase == .background { leftAt = .now }
        if phase == .active { controller?.attach(app) }
        if phase == .active, let leftAt {
          self.leftAt = nil
          Task { await app.comeBack(after: .now - leftAt) }
        }
      }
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
            LayerView(layer: tab.layer)
          }
          .badge(tab.element["badge"].map { Text($0) })
        }
      }
      // Tabs on iPhone, and tabs that can turn into a sidebar on iPad.
      .tabViewStyle(.sidebarAdaptable)
    }
  }

  struct LayerView: View {
    let layer: Layer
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
      .sheet(item: presented(.sheet)) { LayerView(layer: $0).modifier(GuardedSheet(layer: $0)) }
      .fullScreenCover(item: presented(.cover)) { LayerView(layer: $0) }
    }

    private func presented(_ style: Layer.Style) -> Binding<Layer?> {
      Binding {
        layer.presented?.style == style ? layer.presented : nil
      } set: { new in
        // SwiftUI may also write this after the server has already opened another sheet.
        if new == nil, layer.presented?.style == style { app.dismiss(over: layer) }
      }
    }
  }

  struct LoadFailure: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
      ContentUnavailableView {
        Label("Couldn't load this", systemImage: "wifi.exclamationmark")
      } description: {
        Text(message)
      } actions: {
        Button("Try again") { Task { await retry() } }
          .buttonStyle(.borderedProminent)
      }
    }
  }
#endif
