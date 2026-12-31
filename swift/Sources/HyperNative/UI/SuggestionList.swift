#if os(iOS) || os(macOS)
  import SwiftUI

  /// What has the keyboard's focus in a text field with suggestions.
  enum TextFocus: Hashable {
    case field
    case suggestion(Int)
  }

  /// The options under a text field that fit what the user types.
  struct SuggestionList: View {
    let suggestions: [Option]
    let focus: FocusState<TextFocus?>.Binding
    let choose: (Option) -> Void

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(suggestions.enumerated()), id: \.offset) { index, option in
          Divider()
          Button {
            choose(option)
          } label: {
            Text(option.label)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .focused(focus, equals: .suggestion(index))
        }
      }
      .onChange(of: suggestions, initial: true) {
        guard !suggestions.isEmpty else { return }
        let words = suggestions.count == 1 ? "1 suggestion" : "\(suggestions.count) suggestions"
        AccessibilityNotification.Announcement(words).post()
      }
    }
  }
#endif
