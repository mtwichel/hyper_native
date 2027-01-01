#if os(iOS) || os(macOS)
  import SwiftUI

  /// The header of a section, which opens and closes it if it is collapsible.
  struct SectionHeader: View {
    let text: String
    let section: Element?
    let screen: Screen
    @Environment(\.words) private var words

    var body: some View {
      if let section, section.isCollapsible {
        let isOpen = screen.sections.isOpen(section)
        Button {
          withAnimation { screen.sections.toggle(section) }
        } label: {
          HStack(spacing: 8) {
            Text(text)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").imageScale(.small).rotationEffect(.degrees(isOpen ? 90 : 0))
              .accessibilityHidden(true)
          }
          .frame(minHeight: 28)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? words.expanded : words.collapsed)
        .accessibilityAddTraits(.isHeader)
      } else {
        Text(text)
      }
    }
  }
#endif
