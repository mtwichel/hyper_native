#if os(iOS)
  import SwiftUI

  /// What is wrong with an input.
  struct ErrorText: View {
    let error: String

    var body: some View {
      Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red)
    }
  }

  /// An input's label with its error under it, so that a screen reader reads both with the input.
  struct InputLabel: View {
    let node: Node

    var body: some View {
      VStack(alignment: .leading, spacing: 4) {
        Text(node.string("label") ?? "")
        if let error = node.string("error") { ErrorText(error: error) }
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
