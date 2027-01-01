#if os(iOS) || os(macOS)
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

  extension EnvironmentValues {
    /// Whether the system's color behind a list is there, which is the same as that of a card elsewhere.
    @Entry var isOnGroupedPage = false
  }

  struct CardView: View {
    let node: Node
    @Environment(\.isOnGroupedPage) private var isOnGroupedPage

    var body: some View {
      VStack(alignment: .leading, spacing: node.double("spacing") ?? 8) { node.children }
        .environment(\.textAlignment, .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(node.double("padding") ?? 16)
        .background(node.theme.row ?? (isOnGroupedPage ? .groupedRow : .card), in: .rect(cornerRadius: 16))
        .overlay {
          if node.isSelected { RoundedRectangle(cornerRadius: 16).strokeBorder(node.accent, lineWidth: 2) }
        }
        .overlay(alignment: .topTrailing) {
          if node.isSelected {
            Checkmark(node: node).font(.system(size: 9)).foregroundStyle(.background)
              .frame(width: 18, height: 18).background(node.accent, in: .circle).padding(5)
          }
        }
    }
  }

  struct ChipView: View {
    let node: Node

    var body: some View {
      let tone = node.tone ?? (node.isSelected ? node.accent : nil)
      HStack(spacing: 6) {
        if node.isSelected {
          Checkmark(node: node).imageScale(.small)
        } else {
          node.icon("icon")?.imageScale(.small).accessibilityHidden(true)
        }
        Text(node.text)
      }
      .textFont(.subheadline)
      .foregroundStyle(tone ?? .primary)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background((tone ?? node.quietTone).opacity(0.15), in: .capsule)
      .overlay { if node.isSelected { Capsule().strokeBorder(tone ?? .primary, lineWidth: 1.5) } }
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
            if let title = node.string("title") { Text(title).textFont(.headline) }
            if let message = node.string("message") { Text(message).textFont(.subheadline) }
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
