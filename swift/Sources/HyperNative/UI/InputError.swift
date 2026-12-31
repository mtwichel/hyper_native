#if os(iOS) || os(macOS)
  import SwiftUI

  /// What is wrong with an input, if anything.
  struct ErrorText: View {
    let node: Node

    var body: some View {
      if let error = node.string("error") {
        // Not a Label, which the label of a toggle or stepper draws with its icon on a line of its own.
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
          Text(error)
        }
        .textFont(.footnote)
        .foregroundStyle(node.theme.danger ?? .red)
      }
    }
  }

  /// An input's label with its error under it, so that a screen reader reads both with the input.
  struct InputLabel: View {
    let node: Node

    var body: some View {
      VStack(alignment: .leading, spacing: 4) {
        Text(node.string("label") ?? "")
        ErrorText(node: node)
      }
    }
  }

  extension Node {
    /// What a screen reader says for an input whose error is drawn apart from it.
    var spokenLabel: String {
      [string("label") ?? string("placeholder"), string("error")].compactMap { $0 }.joined(separator: ", ")
    }
  }
#endif
