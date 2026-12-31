#if os(iOS) || os(macOS)
  import SwiftUI

  extension Node {
    fileprivate var chosen: [String] { element.values(of: value.wrappedValue) }
    fileprivate var isFull: Bool { int("max").map { chosen.count >= $0 } ?? false }

    fileprivate func choose(_ option: String, _ isOn: Bool) {
      if isOn, isFull { return }
      let values = chosen.filter { $0 != option } + (isOn ? [option] : [])
      value(delay: Node.typingDelay).wrappedValue = values.joined(separator: "\n")
    }
  }

  /// Chips for what is chosen, and a button that opens the list.
  struct MultiPickerView: View {
    let node: Node
    @State private var isOpen = false

    var body: some View {
      VStack(alignment: .leading, spacing: 8) {
        if let label = node.string("label") { Text(label) }
        if !node.chosen.isEmpty {
          FlowLayout(spacing: 8) { ForEach(node.chosen, id: \.self, content: chip) }
        }
        Button(node.string("placeholder") ?? "Choose") { isOpen = true }
          .buttonStyle(.borderless)
          .accessibilityLabel(
            [node.string("label"), node.string("error"), node.string("placeholder") ?? "Choose"]
              .compactMap { $0 }.joined(separator: ", "))
        ErrorText(node: node).accessibilityHidden(true)
      }
      .sheet(isPresented: $isOpen) { MultiPickerList(node: node).sheetSize() }
    }

    private func chip(_ value: String) -> some View {
      let label = node.element.options.first { $0.value == value }?.label ?? value
      return Button {
        node.choose(value, false)
      } label: {
        HStack(spacing: 6) {
          Text(label)
          Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(Color.quietFill, in: .capsule)
        .contentShape(.capsule)
      }
      .buttonStyle(.borderless)
      .foregroundStyle(.primary)
      .accessibilityLabel("Remove \(label)")
    }
  }

  private struct MultiPickerList: View {
    let node: Node
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      NavigationStack {
        Group {
          if node.bool("search") || node.bool("custom") {
            list
              .searchable(
                text: $text, placement: searchPlacement,
                prompt: node.bool("search") ? "Search" : "Add"
              )
              .onSubmit(of: .search, add)
          } else {
            list
          }
        }
        .navigationTitle(node.string("label") ?? "")
        .inlineTitle()
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
      }
    }

    private var searchPlacement: SearchFieldPlacement {
      #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
      #else
        .automatic
      #endif
    }

    private var list: some View {
      let chosen = node.chosen
      let options = node.element.options.filter { !node.bool("search") || $0.contains(text) }
      return List {
        Group {
          if let custom = node.element.customValue(text, chosen: chosen) {
            Button("Add “\(custom)”", systemImage: "plus", action: add).disabled(node.isFull)
          }
          ForEach(Array(options.enumerated()), id: \.offset) { _, option in
            let isOn = chosen.contains(option.value)
            Button {
              node.choose(option.value, !isOn)
            } label: {
              HStack {
                Text(option.label).foregroundStyle(isOn || !node.isFull ? .primary : .secondary)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(node.theme.accent ?? .accentColor) }
              }
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!isOn && node.isFull)
            .accessibilityAddTraits(isOn ? .isSelected : [])
          }
        }
        .bodyFont(.body)
      }
      // As in a screen, not around the list, which is opened from a row that has it.
      .font(nil)
    }

    private func add() {
      guard !node.isFull, let custom = node.element.customValue(text, chosen: node.chosen) else { return }
      node.choose(custom, true)
      text = ""
    }
  }
#endif
