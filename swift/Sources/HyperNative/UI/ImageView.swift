#if os(iOS) || os(macOS)
  import SwiftUI

  struct ImageView: View {
    let node: Node

    private var isCircle: Bool { node.string("shape") == "circle" }
    private var label: String? { node.element.pictureLabel }
    /// An image that already does something can't also open.
    private var isZoomable: Bool { node.bool("zoom") && !node.element.isTappable }

    private var ratio: Double {
      guard !isCircle, let ratio = node.double("ratio"), ratio > 0 else { return 1 }
      return ratio
    }

    private var shape: AnyShape {
      switch node.string("shape") {
      case "circle": AnyShape(.circle)
      case "rounded": AnyShape(.rect(cornerRadius: 12))
      default: AnyShape(.rect)
      }
    }

    var body: some View {
      Color.clear
        .aspectRatio(ratio, contentMode: .fit)
        .overlay {
          let standIn = node.image("fallback-asset")
          NodeImage(node: node) { image in
            if isZoomable {
              ZoomButton(image: image, label: label) { picture(image) }
            } else {
              picture(image)
            }
          } placeholder: { hasFailed in
            ImagePlaceholder(hasFailed: hasFailed && standIn == nil, icon: node.icon("fallback-icon"))
              .overlay { if hasFailed, let standIn { picture(standIn) } }
              .accessibilityElement()
              .accessibilityLabel(label ?? "")
              .accessibilityHidden(label == nil)
          }
        }
        .overlay(alignment: .bottom) { PictureProgress(node: node) }
        .clipShape(shape)
        .contentShape(shape)
        .accessibilityElement(children: isZoomable ? .contain : .ignore)
        .accessibilityLabel(isZoomable ? "" : label ?? "")
        .accessibilityAddTraits(isZoomable ? [] : .isImage)
        .accessibilityHidden(label == nil && !isZoomable)
        .overlay { CornerBadges(node: node) }
    }

    private func picture(_ image: Image) -> some View {
      image.resizable()
        .aspectRatio(contentMode: node.string("fit") == "contain" ? .fit : .fill)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        .contentShape(.rect)
    }
  }

  /// An image from `url`, such as from `node.url("src")`. It loads apart from the app's own requests,
  /// so it carries no cookie or token. `placeholder` gets whether the image could not be loaded.
  public struct RemoteImage<Picture: View, Placeholder: View>: View {
    private let url: URL?
    private let picture: (Image) -> Picture
    private let placeholder: (Bool) -> Placeholder

    public init(
      url: URL?, @ViewBuilder picture: @escaping (Image) -> Picture,
      @ViewBuilder placeholder: @escaping (_ hasFailed: Bool) -> Placeholder
    ) {
      self.url = url
      self.picture = picture
      self.placeholder = placeholder
    }

    public var body: some View {
      if let url {
        AsyncImage(url: url) { phase in
          if let image = phase.image { picture(image) } else { placeholder(phase.error != nil) }
        }
      } else {
        placeholder(true)
      }
    }
  }

  /// The built-in picture that an element names, or else the one at its address.
  struct NodeImage<Picture: View, Placeholder: View>: View {
    let node: Node
    @ViewBuilder let picture: (Image) -> Picture
    @ViewBuilder let placeholder: (_ hasFailed: Bool) -> Placeholder

    var body: some View {
      if let image = node.image("asset") {
        picture(image)
      } else {
        RemoteImage(url: node.url("src"), picture: picture, placeholder: placeholder)
      }
    }
  }

  private struct ImagePlaceholder: View {
    let hasFailed: Bool
    let icon: Image?

    var body: some View {
      Color.quietFill.overlay {
        if hasFailed { (icon ?? Image(systemName: "photo.badge.exclamationmark")).foregroundStyle(.secondary) }
      }
    }
  }

  // MARK: Full screen

  private struct ZoomButton<Label: View>: View {
    let image: Image
    let label: String?
    @ViewBuilder let content: Label
    @State private var isOpen = false
    @Environment(\.words) private var words

    var body: some View {
      Button { isOpen = true } label: { content }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? words.image)
        .accessibilityHint(words.openFullScreen)
        #if os(iOS)
          .fullScreenCover(isPresented: $isOpen) { FullScreenImage(image: image, label: label) }
        #else
          .sheet(isPresented: $isOpen) { FullScreenImage(image: image, label: label).sheetSize(width: 720, height: 540) }
        #endif
    }
  }

  private struct FullScreenImage: View {
    let image: Image
    let label: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.words) private var words

    var body: some View {
      ZoomArea {
        image.resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel(label ?? words.image)
      }
      .ignoresSafeArea()
      .background(Color.page)
      .overlay(alignment: .topTrailing) {
        Button(words.close, systemImage: "xmark") { dismiss() }
          .keyboardShortcut(.cancelAction)
          .labelStyle(.iconOnly)
          .buttonStyle(.bordered)
          .buttonBorderShape(.circle)
          .controlSize(.large)
          #if os(macOS)
            // Otherwise it can't be seen on a light picture.
            .background(.regularMaterial, in: .circle)
          #endif
          .padding()
      }
      .accessibilityAction(.escape) { dismiss() }
    }
  }

#if os(iOS)
  /// Pinching, dragging and double taps, as UIKit has them.
  private struct ZoomArea<Content: View>: UIViewRepresentable {
    @ViewBuilder let content: Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
      let view = UIScrollView()
      view.delegate = context.coordinator
      view.maximumZoomScale = 5
      view.showsHorizontalScrollIndicator = false
      view.showsVerticalScrollIndicator = false
      view.contentInsetAdjustmentBehavior = .never
      let picture = UIHostingConfiguration { content }.margins(.all, 0).makeContentView()
      picture.backgroundColor = .clear
      picture.frame = view.bounds
      picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.addSubview(picture)
      context.coordinator.picture = picture
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped))
      tap.numberOfTapsRequired = 2
      view.addGestureRecognizer(tap)
      return view
    }

    func updateUIView(_ view: UIScrollView, context: Context) {}

    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate {
      var picture: UIView?

      func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

      @objc func doubleTapped(_ tap: UITapGestureRecognizer) {
        guard let view = tap.view as? UIScrollView else { return }
        if view.zoomScale > 1 {
          view.setZoomScale(1, animated: true)
        } else {
          let point = tap.location(in: picture)
          let size = CGSize(width: view.bounds.width / 2.5, height: view.bounds.height / 2.5)
          view.zoom(
            to: CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), size: size),
            animated: true)
        }
      }
    }
  }
#else
  /// Pinching, scrolling and double clicks, as AppKit has them.
  private struct ZoomArea<Content: View>: NSViewRepresentable {
    @ViewBuilder let content: Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
      let view = NSScrollView()
      view.drawsBackground = false
      view.allowsMagnification = true
      view.maxMagnification = 5
      let picture = NSHostingView(rootView: content)
      picture.sizingOptions = []
      picture.autoresizingMask = [.width, .height]
      picture.frame = view.bounds
      view.documentView = picture
      let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleClicked))
      click.numberOfClicksRequired = 2
      view.addGestureRecognizer(click)
      return view
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}

    @MainActor final class Coordinator: NSObject {
      @objc func doubleClicked(_ click: NSClickGestureRecognizer) {
        guard let view = click.view as? NSScrollView, let picture = view.documentView else { return }
        view.animator().setMagnification(view.magnification > 1 ? 1 : 2.5, centeredAt: click.location(in: picture))
      }
    }
  }
#endif
#endif
