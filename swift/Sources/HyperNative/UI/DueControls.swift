#if os(iOS) || os(macOS)
  import SwiftUI

  /// Runs `trigger="after 20s"`. In the background nothing runs, and then it does when the user returns.
  struct DueControls: ViewModifier {
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.scenePhase) private var phase

    private struct Key: Equatable {
      let timers: ScreenTimers
      let isShowing: Bool
    }

    func body(content: Content) -> some View {
      let isShowing = phase != .background && app.visibleScreen === screen
      content.task(id: Key(timers: screen.timers, isShowing: isShowing)) {
        guard isShowing, let seconds = app.untilDue(on: screen) else { return }
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
        // Not tied to the view, which the response may replace. The next one starts when this one is done.
        Task { await app.runDue(on: screen) }
      }
    }
  }
#endif
