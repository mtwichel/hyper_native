#if os(iOS) || os(macOS)
  import SwiftUI

  struct AvatarView: View {
    let node: Node

    var body: some View {
      let name = node.string("name") ?? ""
      Avatar(name: name, url: node.url("src"), size: node.avatarSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityHidden(name.isEmpty)
    }
  }

  /// People who overlap, and how many more there are. It is one thing to a screen reader, with all the names.
  struct AvatarStackView: View {
    let node: Node

    var body: some View {
      let people = node.element.children.drawn.filter { $0.tag == "avatar" }
      let shown = people.prefix(max(1, node.int("max") ?? 5))
      let size = node.avatarSize
      HStack(spacing: -size / 4) {
        ForEach(Array(shown.enumerated()), id: \.offset) { _, person in
          let url = Node(element: person, screen: node.screen, app: node.app, registry: node.registry).url("src")
          Avatar(name: person["name"] ?? "", url: url, size: size).modifier(Ring())
        }
        if people.count > shown.count {
          AvatarCircle(size: size) { AvatarLetters(text: "+\(people.count - shown.count)", size: size) }.modifier(Ring())
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(people.compactMap { $0["name"] }.joined(separator: ", "))
    }
  }

  extension Node {
    fileprivate var avatarSize: CGFloat {
      switch string("size") {
      case "small": 28
      case "large": 72
      default: 40
      }
    }
  }

  private struct Avatar: View {
    let name: String
    let url: URL?
    let size: CGFloat

    var body: some View {
      RemoteImage(url: url) { image in
        image.resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
      } placeholder: { _ in
        AvatarCircle(size: size) {
          let letters = initials(of: name)
          if letters.isEmpty {
            Image(systemName: "person.fill").font(.system(size: size * 0.45))
          } else {
            AvatarLetters(text: letters, size: size)
          }
        }
      }
      .frame(width: size, height: size)
    }
  }

  /// As large as the picture would be, whatever the user's text size.
  private struct AvatarLetters: View {
    let text: String
    let size: CGFloat
    @Environment(\.registry) private var registry

    var body: some View {
      let own = registry?.theme.bodyFont?.withSize(size * 0.38)
      let font = own.map { Font($0 as CTFont) } ?? .system(size: size * 0.38)
      Text(text).font(font.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5).padding(2)
    }
  }

  private struct AvatarCircle<Content: View>: View {
    let size: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.registry) private var registry

    var body: some View {
      let accent = registry?.theme.accent ?? .accentColor
      content
        .foregroundStyle(accent)
        .frame(width: size, height: size)
        .background(accent.opacity(0.15), in: .circle)
        .background(registry?.theme.row ?? .page, in: .circle)
    }
  }

  /// Sets an avatar apart from the one under it.
  private struct Ring: ViewModifier {
    @Environment(\.registry) private var registry

    func body(content: Content) -> some View {
      content.padding(2).background(registry?.theme.row ?? .page, in: .circle)
    }
  }
#endif
