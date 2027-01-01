#if os(iOS) || os(macOS)
  import AVKit
  import SwiftUI

  struct VideoView: View {
    let node: Node

    var body: some View {
      // Another address is another video.
      Player(node: node, url: node.url("src")).id(node.url("src"))
    }
  }

  private struct Player: View {
    let node: Node
    let url: URL?
    @State private var clip = Clip()
    @State private var isInView = false
    @Environment(\.accessibilityReduceMotion) private var movesLess
    #if os(iOS)
      @Environment(\.scenePhase) private var phase
    #endif

    private var label: String? { node.string("label") }
    /// One that already does something leaves the taps to that.
    private var hasControls: Bool { node.string("controls") != "none" && !node.element.isTappable }
    private var isAutomatic: Bool { node.bool("autoplay") }
    private var hasPoster: Bool { node.string("poster") != nil && !clip.hasStarted }

    private var ratio: Double {
      guard let ratio = node.double("ratio"), ratio > 0 else { return 16 / 9 }
      return ratio
    }

    private var isVisible: Bool {
      #if os(iOS)
        if phase == .background { return false }
      #endif
      return clip.isFullScreen || (isInView && node.screen === node.app.visibleScreen)
    }

    var body: some View {
      Color.clear
        .aspectRatio(ratio, contentMode: .fit)
        .overlay { content }
        .clipShape(.rect(cornerRadius: node.string("shape") == "rounded" ? 12 : 0))
        .contentShape(.rect)
        .accessibilityElement(children: hasControls && !clip.hasFailed ? .contain : .ignore)
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil && !hasControls)
        .onAppear {
          isInView = true
          clip.prepare(url, isAutomatic: isAutomatic, movesLess: movesLess, loadsNow: node.string("poster") == nil)
          clip.loops = node.bool("loop")
          clip.follow(isVisible: isVisible)
        }
        .onDisappear {
          isInView = false
          clip.follow(isVisible: clip.isFullScreen)
        }
        .onScrollVisibilityChange(threshold: 0.2) { isInView = $0 }
        .onChange(of: isVisible) { clip.follow(isVisible: isVisible) }
        .onChange(of: node.bool("loop")) { clip.loops = node.bool("loop") }
    }

    @ViewBuilder private var content: some View {
      if clip.hasFailed {
        Color.quietFill.overlay { Image(systemName: "video.slash").foregroundStyle(.secondary) }
      } else if hasPoster {
        poster
      } else if let player = clip.player {
        PlayerSurface(clip: clip, player: player, hasControls: hasControls, covers: node.string("fit") == "cover")
          .allowsHitTesting(hasControls)
      } else {
        Color.quietFill
      }
    }

    private var poster: some View {
      RemoteImage(url: node.url("poster")) { image in
        image.resizable()
          .aspectRatio(contentMode: node.string("fit") == "cover" ? .fill : .fit)
          .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
          .background(.black)
          .clipped()
      } placeholder: { _ in Color.quietFill }
        .overlay {
          if hasControls {
            Button { clip.play() } label: {
              Image(systemName: "play.fill")
                .font(.title)
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(.black.opacity(0.55), in: .circle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(node.words.play)
          }
        }
    }
  }

  /// One video and what it is doing.
  @MainActor @Observable
  final class Clip {
    private(set) var player: AVPlayer?
    private(set) var hasStarted = false
    private(set) var hasFailed = false
    var isFullScreen = false
    @ObservationIgnored var loops = false
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var isMuted = false
    @ObservationIgnored private var playback: Playback?
    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    @ObservationIgnored private var ends: Task<Void, Never>?

    isolated deinit {
      ends?.cancel()
      player?.pause()
    }

    func prepare(_ url: URL?, isAutomatic: Bool, movesLess: Bool, loadsNow: Bool) {
      guard playback == nil else { return }
      self.url = url
      isMuted = isAutomatic
      playback = Playback(isAutomatic: isAutomatic, movesLess: movesLess)
      hasFailed = url == nil
      if loadsNow { load() }
    }

    func play() {
      load()
      guard let player else { return }
      hasStarted = true
      Sound.prepare(isMuted: isMuted)
      player.play()
    }

    func follow(isVisible: Bool) {
      switch playback?.follow(isVisible: isVisible, isPlaying: (player?.rate ?? 0) != 0) {
      case .play: play()
      case .pause: player?.pause()
      case nil: break
      }
    }

    private func load() {
      guard player == nil, let url else { return }
      let item = AVPlayerItem(url: url)
      let player = AVPlayer(playerItem: item)
      player.isMuted = isMuted
      player.allowsExternalPlayback = !isMuted
      // A clip that starts by itself must not keep the screen on.
      player.preventsDisplaySleepDuringVideoPlayback = !isMuted
      self.player = player
      watching = [
        item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
          guard item.status == .failed else { return }
          Task { @MainActor in self?.hasFailed = true }
        },
        // The system's own controls can start it too.
        player.observe(\.rate, options: .new) { [weak self] player, _ in
          guard player.rate != 0 else { return }
          Task { @MainActor in
            guard let self else { return }
            if !self.hasStarted { self.hasStarted = true }
            Sound.prepare(isMuted: self.player?.isMuted ?? true)
          }
        },
      ]
      ends = Task { [weak self] in
        for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map({ _ in }) {
          guard let self, loops else { continue }
          await self.player?.seek(to: .zero)
          self.player?.play()
        }
      }
    }
  }

  /// Lets a video with sound be heard when the phone is on silent, as elsewhere, and one without go along with the user's music.
  /// An app that has chosen for itself keeps what it chose.
  @MainActor private enum Sound {
    #if os(iOS)
      private static var chosen = AVAudioSession.Category.soloAmbient
    #endif

    static func prepare(isMuted: Bool) {
      #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let wanted: AVAudioSession.Category = isMuted ? .ambient : .playback
        // One without sound must not take it from another that has it.
        guard session.category == chosen, wanted != chosen, !(isMuted && chosen == .playback) else { return }
        do {
          try session.setCategory(wanted)
          chosen = wanted
        } catch {}
      #endif
    }
  }

  #if os(iOS)
    private struct PlayerSurface: UIViewControllerRepresentable {
      let clip: Clip
      let player: AVPlayer
      let hasControls: Bool
      let covers: Bool

      func makeCoordinator() -> Coordinator { Coordinator(clip: clip) }

      func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.delegate = context.coordinator
        controller.allowsPictureInPicturePlayback = false
        // What plays on the lock screen is up to the app.
        controller.updatesNowPlayingInfoCenter = false
        return controller
      }

      func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.showsPlaybackControls = hasControls
        // Copying what is in a still is part of the controls too.
        controller.allowsVideoFrameAnalysis = hasControls
        controller.videoGravity = covers ? .resizeAspectFill : .resizeAspect
      }

      @MainActor final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        let clip: Clip
        init(clip: Clip) { self.clip = clip }

        func playerViewController(
          _ controller: AVPlayerViewController,
          willBeginFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator
        ) { clip.isFullScreen = true }

        func playerViewController(
          _ controller: AVPlayerViewController,
          willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator
        ) {
          // The user may swipe it away only halfway, or it would pause while it shrinks.
          coordinator.animate(alongsideTransition: nil) { context in
            MainActor.assumeIsolated { if !context.isCancelled { self.clip.isFullScreen = false } }
          }
        }
      }
    }
  #else
    private struct PlayerSurface: NSViewRepresentable {
      let clip: Clip
      let player: AVPlayer
      let hasControls: Bool
      let covers: Bool

      func makeCoordinator() -> Coordinator { Coordinator(clip: clip) }

      func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.delegate = context.coordinator
        view.showsFullScreenToggleButton = true
        view.updatesNowPlayingInfoCenter = false
        return view
      }

      func updateNSView(_ view: AVPlayerView, context: Context) {
        view.controlsStyle = hasControls ? .inline : .none
        // Copying what is in a still is part of the controls too.
        view.allowsVideoFrameAnalysis = hasControls
        view.videoGravity = covers ? .resizeAspectFill : .resizeAspect
      }

      @MainActor final class Coordinator: NSObject, @preconcurrency AVPlayerViewDelegate {
        let clip: Clip
        init(clip: Clip) { self.clip = clip }

        func playerViewWillEnterFullScreen(_ view: AVPlayerView) { clip.isFullScreen = true }
        func playerViewDidExitFullScreen(_ view: AVPlayerView) { clip.isFullScreen = false }
      }
    }
  #endif
#endif
