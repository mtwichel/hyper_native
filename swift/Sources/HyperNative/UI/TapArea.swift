#if os(iOS) || os(macOS)
  import SwiftUI

  extension EnvironmentValues {
    /// Whether a component is inside another one that reacts to taps.
    @Entry fileprivate var isInControl = false
  }

  /// A control with others inside. A button would take their place for VoiceOver, so this is a tap, with
  /// a button behind it for VoiceOver and the keyboard.
  struct TapArea<Content: View>: View {
    let name: String
    let isBusy: Bool
    let isDisabled: Bool
    let traits: AccessibilityTraits
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
      content
        .environment(\.isInControl, true)
        .contentShape(.rect)
        .opacity(isDisabled ? 0.5 : 1)
        .onTapGesture { if !isBusy, !isDisabled { action() } }
        .background {
          Color.clear
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(traits.union(.isButton))
            .accessibilityRespondsToUserInteraction()
            .accessibilityAction { action() }
            .accessibilitySortPriority(1)
            // Not the content, whose controls may still work.
            .disabled(isDisabled)
        }
        .accessibilityElement(children: .contain)
    }
  }

  /// A control that may be inside another one. Then a tap on it never reaches the outer one, not even
  /// while it is disabled.
  struct OwnTaps: ViewModifier {
    let isDisabled: Bool
    @Environment(\.isInControl) private var isInControl

    func body(content: Content) -> some View {
      if isInControl {
        content.contentShape(.rect).gesture(TapGesture(), isEnabled: isDisabled)
      } else {
        content
      }
    }
  }
#endif
