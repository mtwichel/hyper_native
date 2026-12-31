#if os(iOS) || os(macOS)
  import SwiftUI

  /// A screen with a list: its rows, and what is before and after them. Sections and rows are given to
  /// List directly, which cannot see through type-erased views.
  struct ListView: View {
    let elements: [Element]
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.registry) private var registry

    private var hasOwnGrid: Bool { registry?.hasOwnGrid ?? false }
    private var parts: [ListPart] { elements.listParts(hasOwnGrid: hasOwnGrid) }

    var body: some View {
      List {
        ForEach(parts, id: \.key) { part in
          switch part.kind {
          case .content:
            group(part, section: nil) {
              ContentBesideList(part: part, screen: screen)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            #if os(iOS)
              .listSectionSpacing(12)
            #endif
          case .cards(let grid):
            group(part, section: nil) { GridLines(grid: grid, cards: part.elements, screen: screen) }
              #if os(iOS)
                .listSectionSpacing(12)
              #endif
          case .rows(let section):
            group(part, section: section) {
              // What is in a closed one still belongs to its form, which sends it.
              ForEach(isOpen(section) ? part.elements : [], id: \.key) { ListRow(element: $0.element, screen: screen) }
            }
          }
        }
      }
      #if os(iOS)
        .listStyle(.insetGrouped)
      #else
        .listStyle(.inset)
      #endif
      .refreshable { await Task { await app.load(screen) }.value }
      .background {
        ForEach(elements.takenApart(hasOwnGrid: hasOwnGrid), id: \.uid) {
          Color.clear.modifier(Triggers(element: $0, screen: screen))
        }
      }
    }

    private func isOpen(_ section: Element?) -> Bool { section.map(screen.sections.isOpen) ?? true }

    @ViewBuilder private func group(
      _ part: ListPart, section element: Element?, @ViewBuilder rows: () -> some View
    ) -> some View {
      let header = element?["header"].map { SectionHeader(text: $0, section: element, screen: screen) }
      let footer = isOpen(element) ? element?["footer"] : nil
      #if os(macOS)
        // In a sheet, the Mac leaves room above the first section's rows, so that one isn't a section.
        if part.key == parts.first?.key {
          if let header {
            header.textFont(.subheadline, weight: .semibold).foregroundStyle(.secondary)
              .accessibilityAddTraits(.isHeader)
          }
          rows()
          if let footer {
            Text(footer).textFont(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
          }
        } else {
          section(header: header, footer: footer, rows: rows)
        }
      #else
        section(header: header, footer: footer, rows: rows)
      #endif
    }

    private func section(header: SectionHeader?, footer: String?, @ViewBuilder rows: () -> some View) -> some View {
      Section(content: rows) {
        if let header { header.bodyFont(.headline) }
      } footer: {
        if let footer { Text(footer).bodyFont(.footnote) }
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
      .bodyFont(.body)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private struct ListRow: View {
    let element: Element
    let screen: Screen
    @Environment(\.registry) private var registry

    var body: some View {
      ElementView(element: element, screen: screen)
        // Not around the list, or the Mac's leaves it out here too.
        .bodyFont(.body)
        .environment(\.isRow, true)
        .environment(\.isWholeRow, element.tag == "button")
        .listRowBackground(registry?.theme.row)
        .swipeActions(edge: .trailing) { actions(trailing: true) }
        .swipeActions(edge: .leading) { actions(trailing: false) }
        #if os(macOS)
          // A mouse can't swipe.
          .contextMenu {
            Elements(elements: swipeActions(trailing: false) + swipeActions(trailing: true), screen: screen)
              .environment(\.isInToolbar, true)
          }
        #endif
    }

    private func actions(trailing: Bool) -> some View {
      Elements(elements: swipeActions(trailing: trailing), screen: screen)
        .environment(\.isInSwipe, true)
    }

    private func swipeActions(trailing: Bool) -> [Element] {
      element.children.filter { $0.tag == "swipe-actions" && ($0["edge"] != "leading") == trailing }.flatMap(\.children)
    }
  }

  /// A list where List has no room of its own, such as in a column. It has no swipe actions.
  struct MisplacedList: View {
    let node: Node

    var body: some View {
      let _ = warn(Element.misplacedList)
      VStack(alignment: .leading, spacing: 20) {
        ForEach([node.element].listParts(), id: \.key) { part in
          if case .rows(let section) = part.kind {
            let isOpen = section.map(node.screen.sections.isOpen) ?? true
            VStack(alignment: .leading, spacing: 8) {
              if let header = section?["header"] {
                SectionHeader(text: header, section: section, screen: node.screen)
                  .textFont(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
              }
              if isOpen {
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
                .background(node.theme.row ?? .groupedRow, in: .rect(cornerRadius: 10))
                if let footer = section?["footer"] {
                  Text(footer).textFont(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
                }
              }
            }
          }
        }
      }
    }
  }
#endif
