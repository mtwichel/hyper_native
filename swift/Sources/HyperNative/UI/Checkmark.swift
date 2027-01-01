#if os(iOS) || os(macOS)
  import SwiftUI

  /// Shows that something is chosen without a color. Read aloud only where no control says so already.
  struct Checkmark: View {
    let node: Node

    var body: some View {
      node.iconNamed("check")
        .fontWeight(.semibold)
        .accessibilityLabel(node.words.selected)
        .accessibilityHidden(node.element.isTappable)
    }
  }

  extension Node {
    var accent: Color { theme.accent ?? .accentColor }
    var selectedTrait: AccessibilityTraits { isSelected ? .isSelected : [] }
  }
#endif
