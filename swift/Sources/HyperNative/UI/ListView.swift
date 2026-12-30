#if os(iOS)
  import SwiftUI

  /// A screen with a list: its rows, and what is before and after them. Sections and rows are given to
  /// List directly, which cannot see through type-erased views.
  struct ListView: View {
    let elements: [Element]
    let screen: Screen
    @Environment(HyperApp.self) private var app

    var body: some View {
      List {
        ForEach(elements.listParts, id: \.key) { part in
          switch part.kind {
          case .content:
            Section {
              ContentBesideList(part: part, screen: screen)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listSectionSpacing(12)
          case .rows(let header, let footer):
            Section {
              ForEach(part.elements, id: \.key) { ListRow(element: $0.element, screen: screen) }
            } header: {
              if let header { Text(header) }
            } footer: {
              if let footer { Text(footer) }
            }
          }
        }
      }
      .listStyle(.insetGrouped)
      .refreshable { await Task { await app.load(screen) }.value }
      .background {
        ForEach(elements.takenApart, id: \.uid) {
          Color.clear.modifier(Triggers(element: $0, screen: screen))
        }
      }
    }
  }

  private struct ContentBesideList: View {
    let part: ListPart
    let screen: Screen

    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(part.elements, id: \.key) { ElementView(element: $0.element, screen: screen) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private struct ListRow: View {
    let element: Element
    let screen: Screen
    @Environment(\.registry) private var registry

    var body: some View {
      ElementView(element: element, screen: screen)
        .environment(\.isRow, true)
        .environment(\.isWholeRow, element.tag == "button")
        .listRowBackground(registry?.theme.row)
        .swipeActions(edge: .trailing) { actions(trailing: true) }
        .swipeActions(edge: .leading) { actions(trailing: false) }
    }

    private func actions(trailing: Bool) -> some View {
      let groups = element.children.filter { $0.tag == "swipe-actions" && ($0["edge"] != "leading") == trailing }
      return Elements(elements: groups.flatMap(\.children), screen: screen)
        .environment(\.isInSwipe, true)
    }
  }

  /// A list where List has no room of its own, such as in a column. It has no swipe actions.
  struct MisplacedList: View {
    let node: Node

    var body: some View {
      let _ = warn(Element.misplacedList)
      VStack(alignment: .leading, spacing: 20) {
        ForEach([node.element].listParts, id: \.key) { part in
          if case .rows(let header, let footer) = part.kind {
            VStack(alignment: .leading, spacing: 8) {
              if let header { Text(header).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16) }
              VStack(alignment: .leading, spacing: 0) {
                ForEach(part.elements, id: \.key) { row in
                  if row.key != part.elements.first?.key { Divider().padding(.leading, 16) }
                  ElementView(element: row.element, screen: node.screen)
                    .environment(\.isRow, true)
                    .environment(\.isWholeRow, row.element.tag == "button")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(node.theme.row ?? Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 10))
              if let footer { Text(footer).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16) }
            }
          }
        }
      }
    }
  }
#endif
