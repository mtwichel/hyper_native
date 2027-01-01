#if os(iOS) || os(macOS)
  import SwiftUI

  /// A `text-field` for a phone number. SwiftUI's own shows a changed text only later, when the user may have typed
  /// more. The platform's field takes it at once, with the cursor.
  struct PhoneField: View {
    let node: Node
    let onType: () -> Void
    let onEnd: () -> Void
    @State private var hasAppeared = false

    var body: some View {
      PlatformField(node: node, focuses: node.bool("autofocus") && !hasAppeared, onType: onType, onEnd: onEnd)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { hasAppeared = true }
    }
  }

  @MainActor private struct PlatformField {
    let node: Node
    let focuses: Bool
    let onType: () -> Void
    let onEnd: () -> Void

    var country: String? { node.string("country") }

    /// What to show instead of `text`. Nil if it already means the number that the server gets.
    func replacement(for text: String) -> String? {
      let value = node.value.wrappedValue
      return Phone.sent(text, country: country) == value ? nil : Phone.shown(value, country: country)
    }

    func enter(_ text: String) {
      onType()
      node.value(delay: Node.typingDelay).wrappedValue = Phone.sent(text, country: country)
    }

    func font(_ environment: EnvironmentValues) -> PlatformFont {
      node.theme.bodyFont(.body, at: environment.dynamicTypeSize) ?? .preferredFont(forTextStyle: .body)
    }
  }

  #if os(iOS)
    extension PlatformField: UIViewRepresentable {
      func makeCoordinator() -> Coordinator { Coordinator(self) }

      func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .phonePad
        field.textContentType = .telephoneNumber
        field.adjustsFontForContentSizeCategory = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        if focuses { Task { field.becomeFirstResponder() } }
        return field
      }

      func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.view = self
        field.font = font(context.environment)
        field.placeholder = node.string("placeholder")
        field.accessibilityLabel = node.spokenLabel
        field.isEnabled = context.environment.isEnabled
        if let accent = node.theme.accent { field.tintColor = UIColor(accent) }
        if let text = replacement(for: field.text ?? "") { field.text = text }
      }

      @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var view: PlatformField
        /// Before the last change.
        private var before: (length: Int, cursor: Int)?

        init(_ view: PlatformField) { self.view = view }

        private func cursor(in field: UITextField) -> Int? {
          field.selectedTextRange.map { field.offset(from: field.beginningOfDocument, to: $0.start) }
        }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
          before = cursor(in: field).map { (field.text?.utf16.count ?? 0, $0) }
          return true
        }

        @objc func changed(_ field: UITextField) {
          let text = field.text ?? ""
          defer { before = nil }
          if field.markedTextRange == nil {
            let cursor = cursor(in: field) ?? text.utf16.count
            let isForward = before.map { text.utf16.count < $0.length && cursor == $0.cursor } ?? false
            let new = Phone.format(text, cursor: cursor, country: view.country, skips: isForward)
            if new.text != text { field.text = new.text }
            if new != (text, cursor), let place = field.position(from: field.beginningOfDocument, offset: new.cursor) {
              field.selectedTextRange = field.textRange(from: place, to: place)
            }
          }
          view.enter(field.text ?? "")
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
          field.resignFirstResponder()
          return true
        }

        func textFieldDidEndEditing(_ field: UITextField) { view.onEnd() }
      }
    }
  #else
    extension PlatformField: NSViewRepresentable {
      func makeCoordinator() -> Coordinator { Coordinator(self) }

      func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.bezelStyle = .roundedBezel
        field.contentType = .telephoneNumber
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        if focuses { Task { field.window?.makeFirstResponder(field) } }
        return field
      }

      func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.view = self
        field.font = font(context.environment)
        field.placeholderString = node.string("placeholder")
        field.setAccessibilityLabel(node.spokenLabel)
        field.isEnabled = context.environment.isEnabled
        if let text = replacement(for: field.stringValue) { field.stringValue = text }
      }

      @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var view: PlatformField
        private var isForward = false

        init(_ view: PlatformField) { self.view = view }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
          isForward = command == #selector(NSResponder.deleteForward)
          return false
        }

        func controlTextDidChange(_ notification: Notification) {
          guard let field = notification.object as? NSTextField, let editor = field.currentEditor() as? NSTextView else { return }
          defer { isForward = false }
          if !editor.hasMarkedText() {
            let old = (text: editor.string, cursor: editor.selectedRange().location)
            let new = Phone.format(old.text, cursor: old.cursor, country: view.country, skips: isForward)
            if new.text != old.text { editor.string = new.text }
            if new != old { editor.setSelectedRange(NSRange(location: new.cursor, length: 0)) }
          }
          view.enter(editor.string)
        }

        func controlTextDidEndEditing(_ notification: Notification) { view.onEnd() }
      }
    }
  #endif
#endif
