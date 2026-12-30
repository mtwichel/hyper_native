#if os(iOS)
  import SwiftUI

  /// Shows the app's brief message on the screen that is visible, whichever that is by now.
  struct MessageOverlay: ViewModifier {
    let screen: Screen
    @Environment(HyperApp.self) private var app

    func body(content: Content) -> some View {
      let message = screen === app.visibleScreen ? app.message : nil
      content
        .overlay(alignment: .bottom) {
          if let message {
            MessageView(message: message)
              .onTapGesture { app.finish(message) }
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
        }
        .animation(.snappy, value: message)
    }
  }

  private struct MessageView: View {
    let message: Message

    var body: some View {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        if let symbol { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true) }
        Text(message.text)
      }
      .font(.subheadline)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(.regularMaterial, in: .rect(cornerRadius: 20))
      .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(color.opacity(0.35)) }
      .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
      .padding()
    }

    private var symbol: String? {
      switch message.tone {
      case .success: "checkmark.circle.fill"
      case .warning: "exclamationmark.triangle.fill"
      case .danger: "xmark.octagon.fill"
      case .accent: "info.circle.fill"
      case .secondary, nil: nil
      }
    }

    private var color: Color {
      switch message.tone {
      case .success: .green
      case .warning: .orange
      case .danger: .red
      case .accent: .accentColor
      case .secondary, nil: .secondary
      }
    }
  }

  /// Reads each message aloud, and ends it after a while. Once for the whole app, since a screen may go meanwhile.
  struct MessageTimer: ViewModifier {
    let app: HyperApp

    func body(content: Content) -> some View {
      content.task(id: app.message?.id) {
        guard let message = app.message else { return }
        do {
          // A screen that opens or closes would interrupt it.
          try await Task.sleep(for: .milliseconds(700))
          var text = AttributedString(message.text)
          text.accessibilitySpeechAnnouncementPriority = .high
          AccessibilityNotification.Announcement(text).post()
          // Longer for more to read.
          try await Task.sleep(for: .seconds(max(4, Double(message.text.count) * 0.07)))
          app.finish(message)
        } catch {}
      }
    }
  }
#endif
