#if os(iOS) || os(macOS)
  import SwiftUI

  extension Node {
    fileprivate var chosen: [String] { element.values(of: value.wrappedValue) }
    fileprivate var isFull: Bool { int("max").map { chosen.count >= $0 } ?? false }

    fileprivate func choose(_ option: String, _ isOn: Bool) {
      if !allows(option) { return }
      let values = chosen.filter { $0 != option } + (isOn ? [option] : [])
      value(delay: Node.typingDelay).wrappedValue = values.joined(separator: "\n")
    }
  }

  /// Chips for what is chosen, and a button that opens the list.
  struct MultiPickerView: View {
    let node: Node
    @State private var isOpen = false

    var body: some View {
      if let style = node.string("style"), ["chips", "cards"].contains(style) {
        ChoicesView(node: node, style: style)
      } else {
        picker
      }
    }

    private var picker: some View {
      VStack(alignment: .leading, spacing: 8) {
        if let label = node.string("label") { Text(label) }
        if !node.chosen.isEmpty {
          FlowLayout(spacing: 8) { ForEach(node.chosen, id: \.self, content: chip) }
        }
        Button(node.string("placeholder") ?? node.words.choose) { isOpen = true }
          .buttonStyle(.borderless)
          .accessibilityLabel(
            [node.string("label"), node.string("error"), node.string("placeholder") ?? node.words.choose]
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
      .disabled(!node.allows(value))
      .accessibilityLabel(node.words.remove(label))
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
                prompt: node.bool("search") ? node.words.search : node.words.add
              )
              .onSubmit(of: .search, add)
          } else {
            list
          }
        }
        .navigationTitle(node.string("label") ?? "")
        .inlineTitle()
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button(node.words.done) { dismiss() } }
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
      let options = zip(node.options, node.element.options).filter { !node.bool("search") || $1.contains(text) }
      return List {
        Group {
          if let custom = node.element.customValue(text, chosen: chosen) {
            Button(node.words.addValue(custom), systemImage: "plus", action: add).disabled(node.isFull)
          }
          ForEach(Array(options.enumerated()), id: \.offset) { _, option in
            let value = option.1.value
            let isOn = chosen.contains(value)
            Button {
              node.choose(value, !isOn)
            } label: {
              OptionRow(option: option.0, isChosen: isOn).foregroundStyle(node.allows(value) ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!node.allows(value))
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
