#if os(iOS) || os(macOS)
  import SwiftUI

  struct ScreenView: View {
    let screen: Screen
    var isPushed = false
    @Environment(HyperApp.self) private var app
    @Environment(\.registry) private var registry
    @Environment(\.words) private var words
    @Environment(\.colorScheme) private var scheme
    @State private var isOverPicture = true

    var body: some View {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bars(registry?.theme ?? Theme(), page: page, look: barLook)
        .safeAreaInset(edge: .top, spacing: 0) {
          if let date = screen.outdatedSince { OutdatedNotice(date: date) }
        }
        .modifier(MessageOverlay(screen: screen))
        .modifier(DueControls(screen: screen))
        .navigationTitle(screen.title)
        #if os(iOS)
          .navigationBarTitleDisplayMode(titleDisplay)
          .modifier(ScreenBar(screen: screen, isPushed: isPushed))
        #endif
        // The native one, and the swipe, would go back without asking.
        .navigationBarBackButtonHidden(asksToGoBack)
        .toolbar {
          if asksToGoBack {
            ToolbarItem(placement: Self.leading) {
              Button(words.back, systemImage: "chevron.backward") { app.pop(screen) }
            }
          }
          #if os(macOS)
            if lacksClose { ToolbarItem(placement: .cancellationAction) { Button(words.close) { app.closeSheet(with: screen) } } }
          #endif
          toolbar
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
          MainActions(floating: items("floating"), pinned: items("pinned"), screen: screen)
        }
        #if os(iOS)
          // The two would overlap, so bottom actions take the tab bar's place, as in Mail.
          .toolbarVisibility(items("bottom").isEmpty ? .automatic : .hidden, for: .tabBar)
        #else
          .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        #endif
        .modifier(AccessoryRoom(screen: screen))
        .modifier(Search(element: child("search"), screen: screen))
        .alert(
          screen.confirming?.question?.title ?? "", isPresented: isPresent(\.confirming), presenting: screen.confirming
        ) { element in
          Button(element.question?.button ?? words.ok, role: element["role"] == "destructive" ? .destructive : nil) {
            Task { await app.perform(element, on: screen) }
          }
          Button(words.cancel, role: .cancel) {}
        } message: { element in
          if let message = element.question?.message { Text(message) }
        }
        .alert(screen.errorMessage ?? "", isPresented: isPresent(\.errorMessage)) {
          Button(words.ok) {}
        }
    }

    private var barLook: BarLook {
      guard let content = screen.content else { return .normal }
      return content.hidesBar ? .hidden : content.reachesTop && isOverPicture ? .clear : .normal
    }

    private var page: Color? {
      let theme = registry?.theme
      #if os(iOS)
        // With a colored bar a list doesn't draw its own.
        let hasOwnGrid = registry?.hasOwnGrid ?? false
        if theme?.background == nil, theme?.bar != nil, screen.content?.children.isPlain == false,
          screen.content?.children.contains(where: { $0.holdsList(hasOwnGrid: hasOwnGrid) }) == true
        {
          return Color(.systemGroupedBackground)
        }
      #endif
      return theme?.background
    }

    private var asksToGoBack: Bool { isPushed && app.guardQuestion(closing: [screen]) != nil }

    @ViewBuilder private var content: some View {
      if let content = screen.content {
        ListView(content: content, screen: screen, isOverPicture: $isOverPicture)
      } else if case .failed(let message) = screen.phase {
        LoadFailure(message: message) { await app.load(screen) }
      } else {
        ProgressView()
      }
    }

  #if os(iOS)
    private var titleDisplay: NavigationBarItem.TitleDisplayMode {
      // A large title would push a picture down.
      if screen.content?.reachesTop == true { return .inline }
      // Most pushed screens turn out to be inline, so guess that until one arrives. A colored bar can't become
      // lower later, so there every screen starts that way.
      return switch screen.content == nil && (isPushed || registry?.theme.bar != nil) ? "inline" : screen.content?["title-display"] {
      case "large": .large
      case "inline": .inline
      default: .automatic
      }
    }

    private static let leading = ToolbarItemPlacement.topBarLeading
  #else
    private static let leading = ToolbarItemPlacement.navigation

    /// On iOS a sheet can always be swiped away. Here only a button closes it.
    private var lacksClose: Bool {
      guard app.isInSheet(screen), !isPushed, screen.content != nil || screen.phase != .idle else { return false }
      let buttons = (screen.content?.children ?? []).filter { $0.tag == "toolbar" }.flatMap(\.children).drawn
      return !buttons.contains { $0["close"] != nil || $0["placement"] == "cancel" }
    }

    /// Its window has no place for these.
    @ViewBuilder private var bottomBar: some View {
      let items = items("bottom")
      if !items.isEmpty {
        VStack(spacing: 0) {
          Divider()
          HStack {
            Spacer()
            Elements(elements: items, screen: screen).environment(\.isInToolbar, true)
          }
          .controlSize(.large)
          .padding(12)
        }
        .background(.bar)
      }
    }
  #endif

    private func child(_ tag: String) -> Element? {
      screen.content?.children.first { $0.tag == tag }
    }

    private func isPresent<Value>(_ path: ReferenceWritableKeyPath<Screen, Value?>) -> Binding<Bool> {
      Binding {
        screen[keyPath: path] != nil
      } set: {
        if !$0 { screen[keyPath: path] = nil }
      }
    }

    // MARK: Toolbar

    private static let placements: [String: ToolbarItemPlacement] = {
      var placements: [String: ToolbarItemPlacement] = [
        "primary": .primaryAction, "secondary": .secondaryAction, "cancel": .cancellationAction,
        "confirm": .confirmationAction, "leading": leading, "title": .principal,
      ]
      #if os(iOS)
        placements["bottom"] = .bottomBar
      #endif
      return placements
    }()

    private func items(_ placement: String) -> [Element] {
      (screen.content?.children ?? []).filter { $0.tag == "toolbar" }.flatMap(\.children).drawn
        .filter { ($0["placement"] ?? "primary") == placement }
    }

    // Spelled out because toolbars cannot use ForEach over placements.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
      group("cancel")
      group("leading")
      group("title")
      group("primary")
      group("secondary")
      group("confirm")
      group("bottom")
    }

    @ToolbarContentBuilder private func group(_ name: String) -> some ToolbarContent {
      let items = items(name)
      if !items.isEmpty, let placement = Self.placements[name] {
        ToolbarItemGroup(placement: placement) {
          Elements(elements: items, screen: screen)
            .environment(\.isInToolbar, true)
            // The color for the bar may not be one to read on a picture.
            .tinted(name == "bottom" || barLook == .clear ? nil : registry?.theme.barContent?.fixed(in: scheme))
        }
      }
    }
  }

  /// Says that a screen is old, because the server can't be reached.
  private struct OutdatedNotice: View {
    let date: Date
    @Environment(\.words) private var words

    var body: some View {
      let isToday = Calendar.current.isDateInToday(date)
      let time = date.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
      Label(words.showingOld(time), systemImage: "wifi.exclamationmark")
        .textFont(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.vertical, 8)
        // Not above it, where it would cover a large title.
        .background(.bar, ignoresSafeAreaEdges: .horizontal)
    }
  }

  extension EnvironmentValues {
    @Entry var isInToolbar = false
  }

  private struct Search: ViewModifier {
    let element: Element?
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
      if let element {
        // Only the field is disabled, and not what it is on.
        content.environment(\.isEnabled, isEnabled).searchable(
          text: Binding {
            app.value(of: element, on: screen)
          } set: {
            app.enter($0, into: element, on: screen, delay: Node.typingDelay)
          },
          prompt: element["placeholder"].map { Text($0) }
        )
        .disabled(element.isDisabled)
      } else {
        content
      }
    }
  }
#endif
