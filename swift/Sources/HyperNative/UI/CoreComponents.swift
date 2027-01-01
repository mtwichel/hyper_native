#if os(iOS) || os(macOS)
  import SwiftUI

  extension Registry {
    mutating func registerCore() {
      // Layout
      component("column") { node in
        VStack(alignment: node.horizontalAlignment, spacing: node.double("spacing") ?? 8) { node.children }
          .environment(\.textAlignment, node.textAlignment)
          .modifier(FullWidth(alignment: node.horizontalAlignment))
          .padding(node.double("padding") ?? 0)
      }
      component("row") { node in
        if node.bool("wrap") {
          WrappingRow(node: node)
        } else {
          HStack(alignment: node.verticalAlignment, spacing: node.double("spacing") ?? 8) { node.children }
        }
      }
      // Those in a place where they can scroll are drawn by the screen.
      component("list") { MisplacedList(node: $0) }
      component("grid") { MisplacedGrid(node: $0) }
      component("section") { node in
        VStack(alignment: .leading, spacing: 8) {
          if let header = node.string("header") {
            SectionHeader(text: header, section: node.element, screen: node.screen).textFont(.headline)
          }
          if node.screen.sections.isOpen(node.element) {
            node.children
            if let footer = node.string("footer") { Text(footer).textFont(.footnote).foregroundStyle(.secondary) }
          }
        }
        .environment(\.textAlignment, .leading)
      }
      // Whatever draws elements puts what is in a slot in its place.
      component("slot") { $0.children }
      component("card") { CardView(node: $0) }
      component("carousel") { CarouselView(node: $0) }
      component("spacer") { _ in Spacer() }
      component("divider") { _ in Divider() }

      // Content
      component("text") { TextView(node: $0) }
      component("icon") { node in
        Image(systemName: node.symbol("name") ?? "questionmark.square.dashed")
          .font(node.string("size") == "large" ? .system(size: 56) : node.string("size") == "small" ? .caption : .body)
          .foregroundStyle(node.tone ?? .primary)
          .accessibilityHidden(true)
      }
      component("image") { ImageView(node: $0) }
      component("video") { VideoView(node: $0) }
      component("code-image") { CodeImageView(node: $0) }
      component("avatar") { AvatarView(node: $0) }
      component("avatar-stack") { AvatarStackView(node: $0) }
      component("item") { ItemView(node: $0) }
      component("badge") { BadgeView(node: $0) }
      component("chip") { ChipView(node: $0) }
      component("banner") { BannerView(node: $0) }
      component("progress") { ProgressComponent(node: $0) }
      component("countdown") { CountdownView(node: $0) }
      component("empty") { EmptyStateView(node: $0) }

      // Actions
      component("button", handlesTaps: true) { ButtonView(node: $0) }
      component("menu", handlesTaps: true) { node in
        Menu {
          node.children.environment(\.isInToolbar, true)
        } label: {
          Label(node.string("label") ?? "", systemImage: node.symbol("icon") ?? "ellipsis")
        }
      }

      // Input
      component("form") { $0.children }
      input("text-field") { TextFieldView(node: $0) }
      input("text-area") { TextFieldView(node: $0, isArea: true) }
      input("date-field") { DateFieldView(node: $0) }
      input("file-field") { FileFieldView(node: $0) }
      input("toggle", default: { _ in "false" }) { node in
        Toggle(
          isOn: Binding {
            node.value.wrappedValue == "true"
          } set: {
            node.value.wrappedValue = $0 ? "true" : "false"
          }
        ) { InputLabel(node: node) }
      }
      input("picker", default: { $0.children.first { $0.tag == "option" && !$0.isDisabled }?["value"] ?? "" }) { PickerView(node: $0) }
      input("multi-picker") { MultiPickerView(node: $0) }
      input("stepper", default: { $0["min"] ?? "0" }) { StepperView(node: $0) }
    }
  }

  extension Node {
    fileprivate var horizontalAlignment: HorizontalAlignment {
      switch string("align") {
      case "center": .center
      case "trailing": .trailing
      default: .leading
      }
    }

    fileprivate var textAlignment: TextAlignment {
      switch string("align") {
      case "center": .center
      case "trailing": .trailing
      default: .leading
      }
    }

    fileprivate var verticalAlignment: VerticalAlignment {
      switch string("align") {
      case "top": .top
      case "bottom": .bottom
      default: .center
      }
    }

    var tone: Color? { theme.tone(string("tone")) }

    fileprivate var textStyle: Font.TextStyle {
      switch string("style") {
      case "title": .title2
      case "headline": .headline
      case "subheadline": .subheadline
      case "caption": .caption
      default: .body
      }
    }

    fileprivate var weight: Font.Weight? {
      switch string("weight") {
      case "semibold": .semibold
      case "bold": .bold
      default: nil
      }
    }

    fileprivate var maxLines: Int? { int("max-lines").flatMap { $0 > 0 ? $0 : nil } }

    fileprivate var stepperRange: ClosedRange<Int> {
      let low = int("min") ?? 0
      return low...max(low, int("max") ?? .max)
    }
  }

  private struct TextView: View {
    let node: Node
    @Environment(\.textAlignment) private var alignment

    var body: some View {
      if node.string("style") == "quote" {
        let color = node.tone ?? node.theme.secondary ?? .secondary
        words(color)
          .padding(.leading, 14)
          .overlay(alignment: .leading) { color.opacity(0.5).frame(width: 3) }
          // Else a list's line would start at the words.
          .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
      } else {
        words(node.tone ?? .primary)
      }
    }

    private func words(_ color: Color) -> some View {
      sentence
        .textFont(node.textStyle, weight: node.string("style") == "title" ? .bold : nil)
        .fontWeight(node.weight)
        .foregroundStyle(color)
        .multilineTextAlignment(alignment)
        .lineLimit(node.maxLines)
    }

    @ViewBuilder private var sentence: some View {
      if node.element.children.isEmpty { Text(node.text) } else { InlineText(node: node, style: node.textStyle) }
    }
  }

  private struct FullWidth: ViewModifier {
    let alignment: HorizontalAlignment
    @Environment(\.isCompact) private var isCompact

    func body(content: Content) -> some View {
      content.frame(maxWidth: isCompact ? nil : .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
  }

  extension EnvironmentValues {
    @Entry var isRow = false
    @Entry var isInSwipe = false
    /// The side that lines of a `text` align to, which is that of the column around it.
    @Entry var textAlignment = TextAlignment.leading
    /// Whether a button is a list row by itself, which then reacts wherever it is tapped.
    @Entry var isWholeRow = false
  }

  private struct ItemView: View {
    let node: Node

    /// A row that only does something, such as ticking itself, has no chevron.
    private var opensScreen: Bool {
      let element = node.element
      guard element.isTappable else { return false }
      if let open = element.open { return open == .push }
      return element.request?.method == "GET" && element["target"] == nil && !element.isSignIn
    }

    private func edge(_ tag: String) -> [Element] {
      node.element.children.filter { $0.tag == tag }.flatMap(\.children)
    }

    var body: some View {
      let _ = node.element.warnAboutIgnoredChildren()
      if node.holdsControl {
        // With something to do, the whole row is a button of this name already.
        row(isTextHidden: node.element.isTappable).accessibilityElement(children: .contain)
      } else {
        row(isTextHidden: false).accessibilityElement(children: .combine)
      }
    }

    private func row(isTextHidden: Bool) -> some View {
      let leading = edge("leading")
      let trailing = edge("trailing")
      let quiet = node.string("tone") == "secondary" ? node.theme.quiet : nil
      return HStack(spacing: 12) {
        if !leading.drawn.isEmpty { ItemEdge(elements: leading, node: node).frame(minWidth: 24) }
        if let symbol = node.symbol("icon") {
          Image(systemName: symbol)
            .foregroundStyle(quiet ?? node.theme.accent ?? .accentColor)
            .frame(width: 24)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(node.string("title") ?? "")
            .fontWeight(node.isSelected ? .semibold : nil)
            .foregroundStyle(node.isSelected ? node.accent : quiet ?? .primary)
          if let subtitle = node.string("subtitle") {
            Text(subtitle).textFont(.subheadline).foregroundStyle(quiet ?? .secondary)
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHidden(isTextHidden)
        // Not under text in the leading slot.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        Spacer(minLength: 8)
        if let detail = node.string("detail") {
          Text(detail).foregroundStyle(quiet ?? .secondary).monospacedDigit().accessibilityHidden(isTextHidden)
        }
        if node.isSelected { Checkmark(node: node).foregroundStyle(node.accent) }
        if !trailing.drawn.isEmpty { ItemEdge(elements: trailing, node: node) }
        if node.isBusy {
          ProgressView()
        } else if opensScreen {
          Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
      }
      .frame(minHeight: leastHeight)
    }

    /// Outside a list, nothing else makes it tall enough for a finger.
    private var leastHeight: CGFloat? {
      #if os(iOS)
        node.element.isTappable && !node.isRow ? 44 : nil
      #else
        nil
      #endif
    }
  }

  private struct ButtonView: View {
    let node: Node
    @Environment(\.isInToolbar) private var isInToolbar
    @Environment(\.isInSwipe) private var isInSwipe
    @Environment(\.isWholeRow) private var isWholeRow
    @Environment(\.isCompact) private var isCompact
    @Environment(\.mainActionPlace) private var place

    private var isDestructive: Bool { node.string("role") == "destructive" }

    var body: some View {
      if isInSwipe {
        // A destructive role would remove the row before the server has agreed.
        button(role: nil).tint(node.theme.tone(isDestructive ? "danger" : "accent"))
      } else {
        badged(
          styled
            .tinted(isDestructive ? danger : nil)
            .disabled(node.isBusy))
      }
    }

    private var danger: Color? {
      #if os(macOS)
        // There the role has a color only in menus.
        node.theme.tone("danger")
      #else
        node.theme.danger
      #endif
    }

    /// In a list, `badge` makes a view as wide as the row, even without one to show.
    @ViewBuilder private func badged(_ button: some View) -> some View {
      if place == nil, let badge = node.string("badge") {
        if isCompact {
          HStack(spacing: 4) {
            button
            Text(badge).foregroundStyle(.secondary)
          }
        } else {
          button.badge(Text(badge))
        }
      } else {
        button
      }
    }

    @ViewBuilder private var styled: some View {
      // The role's own red wins over a tint, and only menus need the role for more than that.
      let hasRole = isDestructive && (node.theme.danger == nil || isInToolbar)
      let button = button(role: hasRole ? .destructive : nil)
      switch node.string("style") {
      case let style where place != nil:
        button.mainActionStyle(isSecondary: ["secondary", "outlined"].contains(style), place: place!)
      case "primary" where isInToolbar || isCompact:
        button.buttonStyle(.borderedProminent).buttonShape(isInToolbar ? nil : node.theme.buttonShape)
      case "primary":
        button.buttonStyle(.borderedProminent).controlSize(.large).buttonShape(node.theme.buttonShape)
      case "secondary":
        button.buttonStyle(.bordered).buttonShape(node.theme.buttonShape)
      case "outlined" where !isInToolbar:
        button.buttonStyle(.outlined).buttonShape(node.theme.buttonShape)
      default:
        // In a list this keeps each button's tap area to itself.
        if isInToolbar { button } else { button.buttonStyle(.borderless) }
      }
    }

    private func button(role: ButtonRole?) -> some View {
      Button(role: role, action: node.perform) { label.colored(onFill) }
    }

    @ViewBuilder private var label: some View {
      let label = node.string("label") ?? ""
      if let place {
        MainActionLabel(node: node, place: place)
      } else if let symbol = node.symbol("icon") {
        Label(label, systemImage: symbol).frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading)
          .contentShape(.rect)
      } else if node.string("style") == "primary", !isInToolbar, !isCompact {
        Text(label).frame(maxWidth: .infinity)
      } else {
        Text(label).frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading).contentShape(.rect)
      }
    }

    /// Nil where the system's own is right: on red, on the gray of a button that can't be tapped, and in a bar,
    /// whose glass would change it.
    private var onFill: Color? {
      let style = node.string("style")
      guard style == "primary" || (place != nil && !["secondary", "outlined"].contains(style)), !isInToolbar, !isDestructive, !node.bool("disabled"), !node.isBusy else { return nil }
      return node.theme.onAccent
    }

    private var fillsRow: Bool { isWholeRow && !["primary", "secondary", "outlined"].contains(node.string("style")) }
  }

  private struct TextFieldView: View {
    let node: Node
    /// Whether it holds several lines, and grows with them.
    var isArea = false
    @FocusState private var focus: TextFocus?
    /// Whether the user is typing, rather than done with it.
    @State private var isSuggesting = false

    var body: some View {
      let value = node.limitedValue(delay: Node.typingDelay)
      let text = Binding {
        value.wrappedValue
      } set: {
        // SwiftUI also sets the text that is already there, such as when the field gets the focus.
        if $0 != value.wrappedValue { isSuggesting = true }
        value.wrappedValue = $0
      }
      let suggestions = isSuggesting && !isArea ? node.element.suggestions(for: value.wrappedValue) : []
      VStack(alignment: .leading, spacing: 4) {
        if let label = node.string("label") {
          Text(label).textFont(.caption).foregroundStyle(.secondary)
        }
        if !isArea, node.element.isPhone {
          PhoneField(node: node) {
            isSuggesting = true
          } onEnd: {
            // Unless the focus went to a suggestion.
            Task { if focus == nil { isSuggesting = false } }
          }
        } else {
          field(text)
        }
        if !suggestions.isEmpty {
          SuggestionList(suggestions: suggestions, focus: $focus) {
            isSuggesting = false
            node.choose($0)
          }
        }
        ErrorText(node: node).accessibilityHidden(true)
      }
      .onChange(of: focus) { if focus == nil { isSuggesting = false } }
    }

    private func field(_ text: Binding<String>) -> some View {
      Group {
        if isArea {
          let least = max(1, node.int("min-lines") ?? 3)
          // The Return key adds a line, since the axis is vertical.
          TextField(node.string("placeholder") ?? "", text: text, axis: .vertical)
            .lineLimit(least...max(least, node.int("max-lines") ?? 8))
        } else if node.string("kind") == "password" {
          SecureField(node.string("placeholder") ?? "", text: text)
        } else {
          TextField(node.string("placeholder") ?? "", text: text)
        }
      }
      #if os(macOS)
        .modifier(FieldBorder(isArea: isArea))
      #endif
      .textHints(node, isArea: isArea, focus: $focus)
      .accessibilityLabel(node.spokenLabel)
    }
  }

  private struct StepperView: View {
    let node: Node
    @Environment(\.isCompact) private var isCompact

    var body: some View {
      let value = Int(node.value.wrappedValue) ?? 0
      let count = Binding {
        value
      } set: {
        node.value.wrappedValue = String($0)
      }
      #if os(macOS)
        if isCompact {
          Stepper(node.string("label") ?? "", value: count, in: node.stepperRange)
        } else {
          // Otherwise the number is at the other end of the row.
          LabeledContent {
            HStack(spacing: 6) {
              Text("\(value)").monospacedDigit()
              Stepper(node.spokenLabel, value: count, in: node.stepperRange).labelsHidden()
            }
          } label: {
            InputLabel(node: node)
          }
        }
      #else
        Stepper(value: count, in: node.stepperRange) {
          LabeledContent { Text("\(value)") } label: { InputLabel(node: node) }
        }
      #endif
    }
  }

#if os(macOS)
  /// In a list the Mac would show no field, only its text.
  private struct FieldBorder: ViewModifier {
    let isArea: Bool

    func body(content: Content) -> some View {
      if isArea {
        // The system's border has room for one line only.
        content
          .textFieldStyle(.plain)
          .padding(6)
          .background(Color.quietFill.opacity(0.5), in: .rect(cornerRadius: 6))
          .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }
      } else {
        content.textFieldStyle(.roundedBorder)
      }
    }
  }
#endif

  private struct PickerView: View {
    let node: Node

    var body: some View {
      let picker = Picker(node.string("label") ?? "", selection: node.value) {
        ForEach(node.element.children.filter { $0.tag == "option" }, id: \.uid) { option in
          Text(option["label"] ?? "").tag(option["value"] ?? "")
        }
      }
      let error = ErrorText(node: node)
      switch node.ownStyle ?? node.string("style") {
      case "menu" where node.ownStyle != nil:
        VStack(alignment: .leading, spacing: 4) {
          OptionMenu(node: node)
          error.accessibilityHidden(true)
        }
      case let style? where node.ownStyle != nil:
        ChoicesView(node: node, style: style)
      case "segmented":
        VStack(alignment: .leading, spacing: 6) {
          picker.pickerStyle(.segmented)
          error
        }
      case "inline":
        // Not in a stack, where it would become a wheel.
        picker.pickerStyle(.inline)
        error
      default:
        let menu = picker.pickerStyle(.menu).accessibilityLabel(node.spokenLabel)
        VStack(alignment: .leading, spacing: 4) {
          #if os(macOS)
            // Alone it would be as wide as the row.
            LabeledContent { menu.labelsHidden().fixedSize() } label: { Text(node.string("label") ?? "") }
          #else
            menu
          #endif
          error.accessibilityHidden(true)
        }
      }
    }
  }
#endif
