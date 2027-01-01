#if os(iOS) || os(macOS)
  import SwiftUI

  struct DateFieldView: View {
    let node: Node
    @State private var isChoosing = false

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
            Button(node.words.clear(node.string("label") ?? ""), systemImage: "xmark.circle.fill") { node.value.wrappedValue = "" }
              .labelStyle(.iconOnly)
              .buttonStyle(.borderless)
              .foregroundStyle(.secondary)
          }
        }
      } else {
        // The system's picker always has a value, so this one keeps it until the user is done.
        LabeledContent {
          Button(node.string("placeholder") ?? node.words.choose) { isChoosing = true }
            .buttonStyle(.borderless)
            .accessibilityLabel([node.string("label"), node.string("error"), node.string("placeholder") ?? node.words.choose].compactMap { $0 }.joined(separator: ", "))
        } label: {
          InputLabel(node: node).accessibilityHidden(true)
        }
        .sheet(isPresented: $isChoosing) {
          FirstDate(
            title: node.string("label") ?? "", start: kind.parse(kind.now(in: range)) ?? .now, range: range,
            components: components(kind)
          ) { node.value.wrappedValue = kind.format($0) }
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

  /// Asks for a date where there is none yet. Closing it any other way than with Done chooses nothing.
  private struct FirstDate: View {
    let title: String
    let range: ClosedRange<Date>
    let components: DatePickerComponents
    let choose: (Date) -> Void
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.words) private var words

    init(
      title: String, start: Date, range: ClosedRange<Date>, components: DatePickerComponents,
      choose: @escaping (Date) -> Void
    ) {
      self.title = title
      self.range = range
      self.components = components
      self.choose = choose
      _date = State(initialValue: start)
    }

    var body: some View {
      NavigationStack {
        ScrollView {
          let picker = DatePicker(title, selection: $date, in: range, displayedComponents: components)
            .labelsHidden()
            .environment(\.timeZone, .gmt)
            .padding(.horizontal)
          // The calendar has no look for a time alone.
          if components == .hourAndMinute {
            #if os(iOS)
              picker.datePickerStyle(.wheel)
            #else
              picker.datePickerStyle(.stepperField).padding(.top)
            #endif
          } else {
            picker.datePickerStyle(.graphical)
              #if os(macOS)
                .padding(.vertical)
              #endif
          }
        }
        .navigationTitle(title)
        .inlineTitle()
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(words.cancel) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(words.done) {
              choose(date)
              dismiss()
            }
          }
        }
      }
      .presentationDetents(components == .hourAndMinute ? [.medium] : [.large])
      .sheetSize(width: 320, height: components == .hourAndMinute ? 140 : 240)
    }
  }
#endif
