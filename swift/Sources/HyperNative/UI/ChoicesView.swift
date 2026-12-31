#if os(iOS) || os(macOS)
  import SwiftUI

  extension Node {
    var options: [Node] {
      element.children.filter { $0.tag == "option" }
        .map { Node(element: $0, screen: screen, app: app, registry: registry) }
    }
    fileprivate var optionValue: String { string("value") ?? "" }
    var optionLabel: String { string("label") ?? string("value") ?? "" }
    /// Whether an option has more than a label.
    fileprivate var hasExtras: Bool {
      isDisabled || ["icon", "image", "detail"].contains { string($0) != nil }
    }

    func isChosen(_ option: Node) -> Bool { element.values(of: value.wrappedValue).contains(option.optionValue) }
    func allows(_ option: String) -> Bool { element.allows(option, in: value.wrappedValue) }
    fileprivate func toggle(_ option: Node) {
      guard let next = element.toggling(option.optionValue, in: value.wrappedValue) else { return }
      value(delay: element.tag == "multi-picker" ? Node.typingDelay : .zero).wrappedValue = next
    }
  }

  /// The picture of an option, or its icon.
  private struct OptionPicture: View {
    let option: Node
    var size: Double = 40

    var body: some View {
      Group {
        if let url = option.url("image") {
          RemoteImage(url: url) {
            $0.resizable().scaledToFill()
          } placeholder: { _ in
            Color.quietFill
          }
          .frame(width: size, height: size)
          .clipShape(.rect(cornerRadius: size < 30 ? size / 2 : 8))
        } else {
          option.icon("icon")
        }
      }
      .accessibilityHidden(true)
    }
  }

  /// An option as wide as there is room, with a check at its end once it is chosen.
  struct OptionRow: View {
    let option: Node
    let isChosen: Bool

    var body: some View {
      HStack(spacing: 12) {
        OptionPicture(option: option).foregroundStyle(option.accent)
        VStack(alignment: .leading, spacing: 2) {
          Text(option.optionLabel)
          if let detail = option.string("detail") {
            Text(detail).textFont(.subheadline).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
        if isChosen {
          option.iconNamed("check").fontWeight(.semibold).foregroundStyle(option.accent).accessibilityHidden(true)
        }
      }
      .multilineTextAlignment(.leading)
      .contentShape(.rect)
    }
  }

  /// All options of a picker, as `chips`, `cards` or plain rows.
  struct ChoicesView: View {
    let node: Node
    let style: String

    var body: some View {
      VStack(alignment: .leading, spacing: 8) {
        if let label = node.string("label") {
          Text(label).textFont(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        switch style {
        case "chips": FlowLayout(spacing: 8) { options }
        case "cards": VStack(spacing: 8) { options }
        default: VStack(spacing: 16) { options }
        }
        ErrorText(node: node).accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(node.spokenLabel)
    }

    private var options: some View {
      ForEach(node.options, id: \.element.uid) { option in
        let isChosen = node.isChosen(option)
        Button { node.toggle(option) } label: {
          switch style {
          case "chips": chip(option, isChosen)
          case "cards": card(option, isChosen)
          default: OptionRow(option: option, isChosen: isChosen)
          }
        }
        .buttonStyle(.plain)
        .opacity(node.allows(option.optionValue) || node.isDisabled ? 1 : 0.5)
        .disabled(!node.allows(option.optionValue))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
      }
    }

    private func chip(_ option: Node, _ isChosen: Bool) -> some View {
      HStack(spacing: 6) {
        if isChosen { option.iconNamed("check").imageScale(.small).accessibilityHidden(true) }
        if !isChosen || option.string("image") != nil { OptionPicture(option: option, size: 22).imageScale(.small) }
        Text(option.optionLabel)
        if let detail = option.string("detail") { Text(detail).foregroundStyle(.secondary) }
      }
      .textFont(.subheadline)
      .foregroundStyle(isChosen ? node.accent : .primary)
      .padding(.horizontal, 12)
      .frame(minHeight: 34)
      .background(isChosen ? node.accent.opacity(0.15) : .quietFill, in: .capsule)
      .overlay { if isChosen { Capsule().strokeBorder(node.accent, lineWidth: 1.5) } }
      .contentShape(.capsule)
    }

    private func card(_ option: Node, _ isChosen: Bool) -> some View {
      OptionRow(option: option, isChosen: isChosen)
        .padding(14)
        .background(isChosen ? node.accent.opacity(0.1) : .clear, in: .rect(cornerRadius: 14))
        .overlay {
          RoundedRectangle(cornerRadius: 14)
            .strokeBorder(isChosen ? node.accent : .secondary.opacity(0.3), lineWidth: isChosen ? 2 : 1)
        }
    }
  }

  /// A menu whose options have more than a label, which those of a `Picker` can't show.
  struct OptionMenu: View {
    let node: Node

    var body: some View {
      LabeledContent {
        Menu {
          ForEach(node.options, id: \.element.uid) { option in
            Toggle(isOn: Binding { node.isChosen(option) } set: { _ in node.toggle(option) }) {
              Text(option.optionLabel)
              if let detail = option.string("detail") { Text(detail) }
              option.icon("icon")
            }
            .disabled(!node.allows(option.optionValue))
          }
        } label: {
          HStack(spacing: 4) {
            Text(node.options.first(where: node.isChosen)?.optionLabel ?? "")
            #if os(iOS)
              Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
            #endif
          }
        }
        .fixedSize()
        .accessibilityLabel(node.spokenLabel)
        .accessibilityValue(node.options.first(where: node.isChosen)?.optionLabel ?? "")
      } label: {
        Text(node.string("label") ?? "").accessibilityHidden(true)
      }
    }
  }

  extension Node {
    /// How to draw a picker, if the system's own can't show all that its options have.
    var ownStyle: String? {
      switch string("style") {
      case let style? where style == "chips" || style == "cards": style
      // The system can't turn off one segment.
      case "segmented": options.contains(where: \.isDisabled) ? "chips" : nil
      case "inline": options.contains(where: \.hasExtras) ? "inline" : nil
      default: options.contains(where: \.hasExtras) ? "menu" : nil
      }
    }
  }
#endif
