#if os(iOS)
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
      .sheet(isPresented: $isOpen) { MultiPickerList(node: node) }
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
        .background(Color(.secondarySystemFill), in: .capsule)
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
                text: $text, placement: .navigationBarDrawer(displayMode: .always),
                prompt: node.bool("search") ? "Search" : "Add"
              )
              .onSubmit(of: .search, add)
          } else {
            list
          }
        }
        .navigationTitle(node.string("label") ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
      }
    }

    private var list: some View {
      let chosen = node.chosen
      let options = node.element.options.filter { !node.bool("search") || $0.contains(text) }
      return List {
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
    }

    private func add() {
      guard !node.isFull, let custom = node.element.customValue(text, chosen: node.chosen) else { return }
      node.choose(custom, true)
      text = ""
    }
  }

  /// Rows of views that are as wide as they need to be.
  private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
        subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
      }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
      var frames: [CGRect] = []
      var (x, y, height, widest) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
      for subview in subviews {
        let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        if x > 0, x + size.width > width { (x, y, height) = (0, y + height + spacing, 0) }
        frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
        widest = max(widest, x + size.width)
        x += size.width + spacing
        height = max(height, size.height)
      }
      return (frames, CGSize(width: widest, height: y + height))
    }
  }
#endif
