#if os(iOS) || os(macOS)
  import SwiftUI

  /// What a screen holds: the rows of its lists, and what is before and after them. It is the same List for a
  /// screen without a list, or a swap that adds the first one would draw the whole screen anew. Sections and
  /// rows are given to List directly, which cannot see through type-erased views.
  struct ListView: View {
    /// The `<screen>`.
    let content: Element
    let screen: Screen
    /// Whether the picture that it begins with is still behind the bar.
    @Binding var isOverPicture: Bool
    @Environment(HyperApp.self) private var app
    @Environment(\.registry) private var registry
    /// How large the list is, without what is behind the bars.
    @State private var room = CGSize.zero
    /// How high the bar is, with what is above it.
    @State private var barHeight: CGFloat = 0
    @State private var pictureHeight: CGFloat = 0
    /// What a list leaves on each side of a row.
    @State private var margin: CGFloat = 0

    private var elements: [Element] { content.children }
    private var hasOwnGrid: Bool { registry?.hasOwnGrid ?? false }

    var body: some View {
      let parts = elements.listParts(hasOwnGrid: hasOwnGrid)
      let hasRows = elements.contains { $0.holdsList(hasOwnGrid: hasOwnGrid) }
      let hasEmpty = parts.contains { $0.elements.contains { $0.element.tag == "empty" } }
      let fills = hasEmpty && parts.count == 1
      // Without a list, there are margins only beside an empty state, as it often stands in for one.
      let isPlain = elements.isPlain
      let reachesTop = content.reachesTop
      let hasMargins = hasRows ? !isPlain : hasEmpty && !fills
      let polling = parts.polling
      List {
        ForEach(parts, id: \.key) { part in
          switch part.kind {
          case .content:
            content(
              part, isBeforeRows: isBeforeRows(part, in: parts), fills: fills, hasMargins: hasMargins, isPicture: reachesTop && part.key == parts.first?.key
            )
          case .cards(let grid):
            group(part, isFirst: part.key == parts.first?.key, section: nil) {
              GridLines(grid: grid, cards: part.elements, screen: screen, margin: isPlain ? 16 : 0)
            }
            #if os(iOS)
              .listSectionSpacing(12)
            #endif
          case .rows(let section):
            group(part, isFirst: part.key == parts.first?.key, section: section) {
              #if os(iOS)
                if isPlain { sectionEdge }
              #endif
              // What is in a closed one still belongs to its form, which sends it.
              ForEach(isOpen(section) ? part.elements : [], id: \.key) { ListRow(element: $0.element, screen: screen, isPlain: isPlain) }
                .environment(\.isOnGroupedPage, false)
              #if os(iOS)
                if isPlain { sectionEdge }
              #endif
            }
            #if os(iOS)
              .listSectionSpacing(isPlain ? .custom(0) : .default)
            #endif
          }
        }
      }
      #if os(iOS)
        .listStyle(.insetGrouped)
      #else
        .listStyle(.inset)
      #endif
      .contentMargins(.horizontal, hasMargins ? nil : 0, for: .scrollContent)
      .contentMargins(.top, hasRows && !isPlain && !reachesTop ? nil : 0, for: .scrollContent)
      #if os(iOS)
        // Rows have their own least height.
        .environment(\.defaultMinListRowHeight, 0)
        // The list's own background doesn't always come back after it was hidden.
        .scrollContentBackground(.hidden)
        .background { if hasRows, !isPlain, registry?.theme.background == nil, registry?.theme.bar == nil { Color.groupedPage.ignoresSafeArea() } }
      #else
        .scrollContentBackground(hasRows && registry?.theme.background == nil ? .automatic : .hidden)
      #endif
      .environment(\.isOnGroupedPage, hasRows && !isPlain && registry?.theme.background == nil)
      .environment(\.polledByScreen, Set(polling.map(\.uid)))
      #if os(iOS)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { isOverPicture = pictureHeight == 0 || $1 < pictureHeight - barHeight }
        .ignoresSafeArea(.container, edges: reachesTop ? .top : [])
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barHeight = $0 }
        .modifier(TopEdge(isOver: reachesTop && isOverPicture, isClear: !content.hidesBar || !reachesTop))
        .modifier(BarOverPicture(title: overlayTitle, isOver: isOverPicture, isActive: reachesTop && !content.hidesBar))
      #endif
      .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
      // SwiftUI cancels a refresh when its view changes, which the refresh itself causes.
      .refreshable { await Task { await app.load(screen) }.value }
      .background {
        ForEach(elements.takenApart(hasOwnGrid: hasOwnGrid) + polling, id: \.uid) {
          Color.clear.modifier(Triggers(element: $0, screen: screen))
        }
      }
    }

    #if os(iOS)
      /// Nil if the server has a title of its own.
      private var overlayTitle: String? {
        let items = content.children.filter { $0.tag == "toolbar" }.flatMap(\.children).drawn
        return items.contains { $0["placement"] == "title" } ? nil : screen.title
      }
    #endif

    private func isBeforeRows(_ part: ListPart, in parts: [ListPart]) -> Bool {
      guard let index = parts.firstIndex(where: { $0.key == part.key }), index + 1 < parts.count else { return false }
      if case .content = parts[index + 1].kind { return false }
      return true
    }

    private func content(_ part: ListPart, isBeforeRows: Bool, fills: Bool, hasMargins: Bool, isPicture: Bool) -> some View {
      let row = ForEach(part.elements, id: \.key) { part in
        // In a stack a divider lies flat.
        VStack(spacing: 0) { ElementView(element: part.element, screen: screen) }
          .bodyFont(.body)
          .ownHeight()
          .frame(maxWidth: .infinity, minHeight: fills ? room.height : nil, alignment: fills ? .center : .leading)
      }
      #if os(macOS)
        // Its sections are too far apart, but the one that rows begin has room above it.
        return row
          .padding(.bottom, fills || isBeforeRows ? 0 : 12)
          .padding(.horizontal, hasMargins ? 0 : -16)
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      #else
        return Section {
          sectionEdge
          row
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if isPicture { pictureHeight = $0 } }
            // Out of the margins that the list gives it.
            .padding(.horizontal, isPicture ? -margin : 0)
            .background { if isPicture { Unclipped() } }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if isPicture { margin = max(0, (room.width - $0) / 2) } }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
          sectionEdge
        }
        .listSectionSpacing(12)
      #endif
    }

    #if os(iOS)
      /// iOS cuts off the corners of the first and last row in a section, so these come before and after.
      private var sectionEdge: some View {
        Color.clear.frame(height: 0)
          .accessibilityHidden(true)
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }
    #endif

    private func isOpen(_ section: Element?) -> Bool { section.map(screen.sections.isOpen) ?? true }

    @ViewBuilder private func group(
      _ part: ListPart, isFirst: Bool, section element: Element?, @ViewBuilder rows: () -> some View
    ) -> some View {
      let header = element?["header"].map { SectionHeader(text: $0, section: element, screen: screen) }
      let footer = isOpen(element) ? element?["footer"] : nil
      #if os(macOS)
        // In a sheet, the Mac leaves room above the first section's rows, so that one isn't a section.
        if isFirst {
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

  extension View {
    /// List measures a row and then offers it that height, which can be a fraction too little. Stacks inside
    /// stacks then take a whole line from a text, so this doesn't pass the offer on.
    fileprivate func ownHeight() -> some View { fixedSize(horizontal: false, vertical: true) }
  }

  private struct ListRow: View {
    let element: Element
    let screen: Screen
    let isPlain: Bool
    @Environment(\.registry) private var registry

    var body: some View {
      ElementView(element: element, screen: screen)
        .ownHeight()
        #if os(iOS)
          // As high as the system's, with the room it leaves above and below.
          .frame(minHeight: 22)
        #endif
        // Not around the list, or the Mac's leaves it out here too.
        .bodyFont(.body)
        .environment(\.isRow, true)
        .environment(\.isWholeRow, element.tag == "button")
        .listRowBackground(registry?.theme.row ?? (isPlain ? .clear : nil))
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
      let isPlain = node.string("style") == "plain"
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
                .background(node.theme.row ?? (isPlain ? .clear : .groupedRow), in: .rect(cornerRadius: isPlain ? 0 : 10))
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
