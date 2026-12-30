#if os(iOS)
  import SwiftUI

  struct WrappingRow: View {
    let node: Node

    private var align: Double {
      switch node.string("align") {
      case "top": 0
      case "bottom": 1
      default: 0.5
      }
    }

    var body: some View {
      FlowLayout(spacing: node.double("spacing") ?? 8, align: align) {
        Elements(elements: node.element.children.filter { $0.tag != "spacer" }, screen: node.screen)
      }
      .environment(\.isRow, false)
    }
  }

  struct CardView: View {
    let node: Node

    var body: some View {
      VStack(alignment: .leading, spacing: node.double("spacing") ?? 8) { node.children }
        .environment(\.textAlignment, .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(node.double("padding") ?? 16)
        .background(node.theme.row ?? Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
    }
  }

  struct ChipView: View {
    let node: Node

    var body: some View {
      HStack(spacing: 6) {
        node.icon("icon")?.imageScale(.small).accessibilityHidden(true)
        Text(node.text)
      }
      .font(.subheadline)
      .foregroundStyle(node.tone ?? .primary)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background((node.tone ?? node.quietTone).opacity(0.15), in: .capsule)
      .opacity(node.isBusy ? 0.5 : 1)
    }
  }

  /// The words keep the usual color, since a tone is hard to read on itself.
  struct BannerView: View {
    let node: Node

    var body: some View {
      let tone = node.tone ?? node.quietTone
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          node.icon("icon")?.foregroundStyle(tone).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            if let title = node.string("title") { Text(title).font(.headline) }
            if let message = node.string("message") { Text(message).font(.subheadline) }
          }
          .accessibilityElement(children: .combine)
        }
        if !node.element.children.drawn.isEmpty { FlowLayout { node.children } }
      }
      .environment(\.textAlignment, .leading)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(14)
      .background(tone.opacity(0.15), in: .rect(cornerRadius: 12))
    }
  }

  extension Node {
    /// For what has no tone.
    fileprivate var quietTone: Color { theme.secondary ?? .secondary }
  }
#endif
