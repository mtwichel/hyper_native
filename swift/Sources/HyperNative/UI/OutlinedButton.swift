#if os(iOS) || os(macOS)
  import SwiftUI

  /// As large as `.bordered`, with a line instead of a fill. The system has none of its own.
  struct OutlinedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
      let color = configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.tint)
      return configuration.label
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .foregroundStyle(isEnabled ? color : AnyShapeStyle(.tertiary))
        .background { ButtonBorderShape.buttonBorder.strokeBorder(isEnabled ? color : AnyShapeStyle(.quaternary)) }
        .contentShape(ButtonBorderShape.buttonBorder)
        .opacity(configuration.isPressed ? 0.5 : 1)
    }
  }

  extension ButtonStyle where Self == OutlinedButtonStyle {
    static var outlined: OutlinedButtonStyle { OutlinedButtonStyle() }
  }
#endif
