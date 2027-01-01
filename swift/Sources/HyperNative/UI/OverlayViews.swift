#if os(iOS) || os(macOS)
  import SwiftUI

  extension EnvironmentValues {
    /// Whether a component is on top of a picture, and so must be readable on any color.
    @Entry fileprivate var isOnPicture = false
  }

  /// The badges on an `image`. They are part of it: it has the taps, and VoiceOver reads them with it.
  struct CornerBadges: View {
    let node: Node

    var body: some View {
      ZStack {
        ForEach(Corner.allCases, id: \.self) { corner in
          let badges = node.element.badges(in: corner)
          if !badges.isEmpty {
            HStack(spacing: 4) { Elements(elements: badges, screen: node.screen) }
              .padding(8)
              .padding(.bottom, node.element.progressBar == nil ? 0 : PictureProgress.height)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
          }
        }
      }
      .onPicture()
    }
  }

  struct PictureProgress: View {
    static let height: CGFloat = 4
    let node: Node

    var body: some View {
      if let bar = node.element.progressBar {
        Elements(elements: [bar], screen: node.screen).onPicture()
      }
    }
  }

  extension View {
    fileprivate func onPicture() -> some View {
      environment(\.isOnPicture, true).environment(\.isRow, false).allowsHitTesting(false).accessibilityHidden(true)
    }
  }

  extension Corner {
    fileprivate var alignment: Alignment {
      switch self {
      case .topLeading: .topLeading
      case .topTrailing: .topTrailing
      case .bottomLeading: .bottomLeading
      case .bottomTrailing: .bottomTrailing
      }
    }
  }

  struct BadgeView: View {
    let node: Node
    @Environment(\.isOnPicture) private var isOnPicture
    @Environment(\.self) private var environment

    var body: some View {
      let text = Text(node.text)
        .textFont(.caption, weight: .semibold)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
      if !isOnPicture {
        text
          .background((node.tone ?? node.theme.secondary ?? .secondary).opacity(0.15), in: .capsule)
          .foregroundStyle(node.tone ?? node.theme.secondary ?? .secondary)
      } else if let tone = node.string("tone") == "secondary" ? node.theme.secondary : node.tone {
        text.lineLimit(1).background(tone, in: .capsule).foregroundStyle(tone.contrast(in: environment))
      } else {
        text.lineLimit(1).background(.black.opacity(0.72), in: .capsule).foregroundStyle(.white)
      }
    }
  }

  struct ProgressComponent: View {
    let node: Node
    @Environment(\.isOnPicture) private var isOnPicture
    @Environment(\.self) private var environment

    var body: some View {
      if let value = node.element.progressValue {
        if isOnPicture {
          let color = node.theme.accent ?? .accentColor
          GeometryReader { space in
            color.frame(width: space.size.width * value)
          }
          .frame(height: PictureProgress.height)
          .background(color.contrast(in: environment))
        } else {
          ProgressView(value: value)
        }
      } else {
        ProgressView()
      }
    }
  }

  extension Color {
    /// Black or white, whichever can be read on this color. The contrast is always over 4.5 to 1.
    func contrast(in environment: EnvironmentValues) -> Color {
      let color = resolve(in: environment)
      let luminance = 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
      return luminance > 0.179 ? .black : .white
    }
  }
#endif
