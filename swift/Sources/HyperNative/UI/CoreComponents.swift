#if os(iOS)
  import SwiftUI

  extension Registry {
    mutating func registerCore() {
      // Layout
      component("column") { node in
        VStack(alignment: node.horizontalAlignment, spacing: node.double("spacing") ?? 8) { node.children }
          .modifier(FullWidth(alignment: node.horizontalAlignment))
          .padding(node.double("padding") ?? 0)
      }
      component("row") { node in
        HStack(alignment: node.verticalAlignment, spacing: node.double("spacing") ?? 8) { node.children }
      }
      component("list") { ListView(node: $0) }
      component("section") { node in
        VStack(alignment: .leading, spacing: 8) {
          if let header = node.string("header") { Text(header).font(.headline) }
          node.children
          if let footer = node.string("footer") { Text(footer).font(.footnote).foregroundStyle(.secondary) }
        }
      }
      component("spacer") { _ in Spacer() }
      component("divider") { _ in Divider() }

      // Content
      component("text") { node in
        Text(node.text)
          .font(node.font)
          .fontWeight(node.weight)
          .foregroundStyle(node.tone ?? .primary)
      }
      component("icon") { node in
        Image(systemName: node.symbol("name") ?? "questionmark.square.dashed")
          .font(node.string("size") == "large" ? .system(size: 56) : node.string("size") == "small" ? .caption : .body)
          .foregroundStyle(node.tone ?? .primary)
          .accessibilityHidden(true)
      }
      component("image") { node in
        AsyncImage(url: node.string("src").flatMap { URL(string: $0, relativeTo: node.screen.url) }) { image in
          image.resizable().scaledToFill()
        } placeholder: {
          Color(.secondarySystemFill)
        }
        .aspectRatio(node.double("ratio") ?? 1, contentMode: .fit)
        .clipped()
        .accessibilityLabel(node.string("label") ?? "")
        .accessibilityHidden(node.string("label") == nil)
      }
      component("item") { ItemView(node: $0) }
      component("badge") { node in
        Text(node.text)
          .font(.caption.weight(.semibold))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background((node.tone ?? .secondary).opacity(0.15), in: .capsule)
          .foregroundStyle(node.tone ?? .secondary)
      }
      component("progress") { node in
        if let value = node.double("value") { ProgressView(value: min(max(value, 0), 1)) } else { ProgressView() }
      }
      component("empty") { node in
        ContentUnavailableView(
          node.string("title") ?? "", systemImage: node.symbol("icon") ?? "tray",
          description: node.string("message").map { Text($0) })
      }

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
      input("toggle", default: { _ in "false" }) { node in
        Toggle(
          node.string("label") ?? "",
          isOn: Binding {
            node.value.wrappedValue == "true"
          } set: {
            node.value.wrappedValue = $0 ? "true" : "false"
          })
      }
      input("picker", default: { $0.children.first { $0.tag == "option" }?["value"] ?? "" }) { PickerView(node: $0) }
      input("stepper", default: { $0["min"] ?? "0" }) { node in
        let value = Int(node.value.wrappedValue) ?? 0
        Stepper(
          value: Binding {
            value
          } set: {
            node.value.wrappedValue = String($0)
          }, in: node.stepperRange
        ) {
          LabeledContent(node.string("label") ?? "", value: "\(value)")
        }
      }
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

    fileprivate var verticalAlignment: VerticalAlignment {
      switch string("align") {
      case "top": .top
      case "bottom": .bottom
      default: .center
      }
    }

    fileprivate var tone: Color? {
      switch string("tone") {
      case "accent": .accentColor
      case "secondary": .secondary
      case "success": .green
      case "warning": .orange
      case "danger": .red
      default: nil
      }
    }

    fileprivate var font: Font {
      switch string("style") {
      case "title": .title2.bold()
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

    fileprivate var stepperRange: ClosedRange<Int> {
      let low = int("min") ?? 0
      return low...max(low, int("max") ?? .max)
    }
  }

  private struct FullWidth: ViewModifier {
    let alignment: HorizontalAlignment
    @Environment(\.isCompact) private var isCompact

    func body(content: Content) -> some View {
      content.frame(maxWidth: isCompact ? nil : .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
  }

  // Sections and rows are given to List directly, which cannot see through type-erased views.
  private struct ListView: View {
    let node: Node

    var body: some View {
      List {
        ForEach(node.element.children.keyed, id: \.key) { child in
          if child.element.tag == "section" {
            Section {
              ForEach(child.element.children.keyed, id: \.key) { row($0.element) }
            } header: {
              if let header = child.element["header"] { Text(header) }
            } footer: {
              if let footer = child.element["footer"] { Text(footer) }
            }
          } else {
            row(child.element)
          }
        }
      }
      .listStyle(.insetGrouped)
      .refreshable { await Task { await node.app.load(node.screen) }.value }
    }

    private func row(_ element: Element) -> some View {
      ElementView(element: element, screen: node.screen)
        .environment(\.isWholeRow, element.tag == "button")
        .swipeActions(edge: .trailing) { actions(element, trailing: true) }
        .swipeActions(edge: .leading) { actions(element, trailing: false) }
    }

    private func actions(_ element: Element, trailing: Bool) -> some View {
      let groups = element.children.filter { $0.tag == "swipe-actions" && ($0["edge"] != "leading") == trailing }
      return Elements(elements: groups.flatMap(\.children), screen: node.screen)
        .environment(\.isInSwipe, true)
    }
  }

  extension EnvironmentValues {
    @Entry fileprivate var isInSwipe = false
    /// Whether a button is a list row by itself, which then reacts wherever it is tapped.
    @Entry fileprivate var isWholeRow = false
  }

  private struct ItemView: View {
    let node: Node

    /// A row that only does something, such as ticking itself, has no chevron.
    private var opensScreen: Bool {
      let element = node.element
      guard element.isTappable else { return false }
      if let open = element.open { return open == .push }
      return element.request?.method == "GET" && element["target"] == nil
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
      return HStack(spacing: 12) {
        if !leading.isEmpty { ItemEdge(elements: leading, node: node).frame(minWidth: 24) }
        if let symbol = node.symbol("icon") {
          Image(systemName: symbol)
            .foregroundStyle(Color.accentColor)
            .frame(width: 24)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(node.string("title") ?? "")
          if let subtitle = node.string("subtitle") {
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHidden(isTextHidden)
        // Not under text in the leading slot.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        Spacer(minLength: 8)
        if let detail = node.string("detail") {
          Text(detail).foregroundStyle(.secondary).monospacedDigit().accessibilityHidden(isTextHidden)
        }
        if !trailing.isEmpty { ItemEdge(elements: trailing, node: node) }
        if node.isBusy {
          ProgressView()
        } else if opensScreen {
          Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
      }
    }
  }

  private struct ButtonView: View {
    let node: Node
    @Environment(\.isInToolbar) private var isInToolbar
    @Environment(\.isInSwipe) private var isInSwipe
    @Environment(\.isWholeRow) private var isWholeRow
    @Environment(\.isCompact) private var isCompact

    private var isDestructive: Bool { node.string("role") == "destructive" }

    var body: some View {
      if isInSwipe {
        // A destructive role would remove the row before the server has agreed.
        button(role: nil).tint(isDestructive ? .red : .accentColor)
      } else {
        styled
          .disabled(node.bool("disabled") || node.isBusy)
          .badge(node.string("badge").map { Text($0) })
      }
    }

    @ViewBuilder private var styled: some View {
      let button = button(role: isDestructive ? .destructive : nil)
      switch node.string("style") {
      case "primary" where isInToolbar || isCompact:
        button.buttonStyle(.borderedProminent)
      case "primary":
        button.buttonStyle(.borderedProminent).controlSize(.large)
      case "secondary":
        button.buttonStyle(.bordered)
      default:
        // In a list this keeps each button's tap area to itself.
        if isInToolbar { button } else { button.buttonStyle(.borderless) }
      }
    }

    private func button(role: ButtonRole?) -> some View {
      Button(role: role, action: node.perform) {
        let label = node.string("label") ?? ""
        if let symbol = node.symbol("icon") {
          Label(label, systemImage: symbol).frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading)
            .contentShape(.rect)
        } else if node.string("style") == "primary", !isInToolbar, !isCompact {
          Text(label).frame(maxWidth: .infinity)
        } else {
          Text(label).frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading).contentShape(.rect)
        }
      }
    }

    private var fillsRow: Bool { isWholeRow && !["primary", "secondary"].contains(node.string("style")) }
  }

  private struct TextFieldView: View {
    let node: Node

    var body: some View {
      let text = node.value(delay: .milliseconds(300))
      VStack(alignment: .leading, spacing: 4) {
        if let label = node.string("label") {
          Text(label).font(.caption).foregroundStyle(.secondary)
        }
        Group {
          if node.string("kind") == "password" {
            SecureField(node.string("placeholder") ?? "", text: text)
          } else {
            TextField(node.string("placeholder") ?? "", text: text)
              .keyboardType(keyboard)
              .textInputAutocapitalization(node.string("kind") == "email" ? .never : nil)
          }
        }
        .accessibilityLabel(node.string("label") ?? node.string("placeholder") ?? "")
        if let error = node.string("error") {
          Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red)
        }
      }
    }

    private var keyboard: UIKeyboardType {
      switch node.string("kind") {
      case "email": .emailAddress
      case "number": .decimalPad
      default: .default
      }
    }
  }

  private struct PickerView: View {
    let node: Node

    var body: some View {
      let picker = Picker(node.string("label") ?? "", selection: node.value) {
        ForEach(node.element.children.filter { $0.tag == "option" }, id: \.uid) { option in
          Text(option["label"] ?? "").tag(option["value"] ?? "")
        }
      }
      switch node.string("style") {
      case "segmented": picker.pickerStyle(.segmented)
      case "inline": picker.pickerStyle(.inline)
      default: picker.pickerStyle(.menu)
      }
    }
  }
#endif
