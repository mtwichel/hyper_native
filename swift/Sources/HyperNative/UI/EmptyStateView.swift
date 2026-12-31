#if os(iOS) || os(macOS)
  import SwiftUI

  struct EmptyStateView: View {
    let node: Node

    var body: some View {
      // Inside something that scrolls there is no limit, so the first one always fits.
      ViewThatFits(in: .vertical) {
        content.frame(maxHeight: .infinity)
        ScrollView { content }
      }
    }

    private var content: some View {
      let (picture, actions) = node.element.emptyParts
      return VStack(spacing: 8) {
        if !picture.isEmpty {
          VStack(spacing: 8) { Elements(elements: picture, screen: node.screen) }
            .frame(maxWidth: 240)
            .padding(.bottom, 8)
        } else if let icon = node.icon("icon") {
          icon.font(.system(size: 48)).foregroundStyle(node.theme.secondary ?? .secondary)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
        }
        Text(node.string("title") ?? "").textFont(.title2, weight: .bold).accessibilityAddTraits(.isHeader)
        if let message = node.string("message") {
          Text(message).textFont(.subheadline).foregroundStyle(node.theme.secondary ?? .secondary)
        }
        if !actions.isEmpty {
          VStack(spacing: 8) { Elements(elements: actions, screen: node.screen) }
            .frame(maxWidth: 360)
            .padding(.top, 8)
        }
      }
      .environment(\.isRow, false)
      .environment(\.textAlignment, .center)
      .multilineTextAlignment(.center)
      .padding(32)
      .frame(maxWidth: .infinity)
    }
  }
#endif
