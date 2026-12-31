#if os(iOS) || os(macOS)
  import SwiftUI

  extension View {
    /// The keyboard that suits what a text field is for, and what the system can fill in.
    func textHints(_ node: Node, isArea: Bool, focus: FocusState<TextFocus?>.Binding) -> some View {
      modifier(TextHints(node: node, isArea: isArea, focus: focus))
    }
  }

  private struct TextHints: ViewModifier {
    let node: Node
    let isArea: Bool
    let focus: FocusState<TextFocus?>.Binding
    @State private var hasAppeared = false

    private var kind: String? { isArea ? nil : node.string("kind") }
    /// Not a name or address of some kind, which would be spoiled by corrections.
    private var isProse: Bool { !["email", "number", "password", "code", "url", "username"].contains(kind) }

    func body(content: Content) -> some View {
      content
        .textContentType(contentType)
        #if os(iOS)
          .keyboardType(keyboard)
          .textInputAutocapitalization(capitalization)
        #endif
        .autocorrectionDisabled(node.string("autocorrect").map { $0 == "off" } ?? !isProse)
        .focused(focus, equals: .field)
        .onAppear {
          guard !hasAppeared else { return }
          hasAppeared = true
          if node.bool("autofocus") { Task { focus.wrappedValue = .field } }
        }
    }

  #if os(iOS)
    private var keyboard: UIKeyboardType {
      switch kind {
      case "email": .emailAddress
      case "number": .decimalPad
      case "code": .numberPad
      case "url": .URL
      default: .default
      }
    }

    private var capitalization: TextInputAutocapitalization {
      switch node.string("autocapitalize") {
      case "none": .never
      case "sentences": .sentences
      case "words": .words
      case "characters": .characters
      default: isProse ? .sentences : .never
      }
    }

    private typealias ContentType = UITextContentType
  #else
    private typealias ContentType = NSTextContentType
  #endif

    private var contentType: ContentType? {
      switch kind {
      case "email": .emailAddress
      case "code": .oneTimeCode
      case "url": .URL
      case "username": .username
      default: nil
      }
    }
  }

  extension Node {
    /// An input's value, no longer than its `max-length`.
    func limitedValue(delay: Duration) -> Binding<String> {
      let value = value(delay: delay)
      return Binding {
        value.wrappedValue
      } set: { new in
        let limited = new.limited(to: int("max-length"), after: value.wrappedValue)
        value.wrappedValue = new
        // The field shows what was typed until its value changes once more.
        if limited != new { Task { value.wrappedValue = limited } }
      }
    }
  }
#endif
