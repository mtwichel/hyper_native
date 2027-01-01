#if os(iOS) || os(macOS)
  import SwiftUI

  /// The time that is left, as text or as a bar. Its request is sent by its screen.
  struct CountdownView: View {
    let node: Node

    private var whole: Double { node.element.delay ?? 0 }

    var body: some View {
      if let end = node.screen.timers[node.element.uid]?.at {
        // From the end back, so that it changes when a second does.
        TimelineView(.periodic(from: end - whole.rounded(.up), by: 1)) { timeline in
          left(TimeLeft(end.timeIntervalSince(timeline.date)))
        }
      } else {
        left(TimeLeft(whole))
      }
    }

    private func left(_ time: TimeLeft) -> some View {
      Group {
        if node.string("style") == "bar" {
          let total = node.double("total") ?? whole
          let value = total > 0 ? min(1, max(0, Double(time.seconds) / total)) : 0
          ProgressView(value: value).tint(node.tone).animation(.linear, value: value)
        } else {
          Text(time.clock).monospacedDigit().foregroundStyle(node.tone ?? .primary)
        }
      }
      // VoiceOver reads it when the user goes there, and not whenever it changes.
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(node.string("label") ?? node.words.timeLeft)
      .accessibilityValue(time.spoken(node.words))
      .accessibilityAddTraits(.updatesFrequently)
    }
  }
#endif
