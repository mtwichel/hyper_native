#if os(iOS)
  import SwiftUI

  struct DateFieldView: View {
    let node: Node

    var body: some View {
      let kind = DateKind(name: node.string("kind"))
      let range = kind.range(min: node.string("min"), max: node.string("max"))
      if let value = kind.parse(node.value.wrappedValue) {
        HStack {
          DatePicker(
            selection: Binding {
              value
            } set: {
              // Wheels report every value they pass.
              node.value(delay: .milliseconds(500)).wrappedValue = kind.format($0)
            }, in: range, displayedComponents: components(kind)
          ) { InputLabel(node: node) }
          .environment(\.timeZone, .gmt)
          if node.bool("clearable") {
            Button("Clear \(node.string("label") ?? "")", systemImage: "xmark.circle.fill") { node.value.wrappedValue = "" }
              .labelStyle(.iconOnly)
              .buttonStyle(.borderless)
              .foregroundStyle(.secondary)
          }
        }
      } else {
        // The system's picker always has a value, so it starts from now.
        LabeledContent {
          Button(node.string("placeholder") ?? "Choose") { node.value.wrappedValue = kind.now(in: range) }
            .buttonStyle(.borderless)
            .accessibilityLabel([node.string("label"), node.string("error"), node.string("placeholder") ?? "Choose"].compactMap { $0 }.joined(separator: ", "))
        } label: {
          InputLabel(node: node).accessibilityHidden(true)
        }
      }
    }

    private func components(_ kind: DateKind) -> DatePickerComponents {
      switch kind {
      case .date: .date
      case .time: .hourAndMinute
      case .datetime: [.date, .hourAndMinute]
      }
    }
  }
#endif
