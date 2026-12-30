#if os(iOS)
  import SwiftUI

  struct ImageView: View {
    let node: Node

    private var isCircle: Bool { node.string("shape") == "circle" }
    private var label: String? { node.string("label") }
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
          RemoteImage(url: node.url("src")) { image in
            if isZoomable {
              ZoomButton(image: image, label: label) { picture(image) }
            } else {
              picture(image)
            }
          } placeholder: { hasFailed in
            ImagePlaceholder(hasFailed: hasFailed)
              .accessibilityElement()
              .accessibilityLabel(label ?? "")
              .accessibilityHidden(label == nil)
          }
        }
        .clipShape(shape)
        .contentShape(shape)
        .accessibilityElement(children: isZoomable ? .contain : .ignore)
        .accessibilityLabel(isZoomable ? "" : label ?? "")
        .accessibilityAddTraits(isZoomable ? [] : .isImage)
        .accessibilityHidden(label == nil && !isZoomable)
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

  private struct ImagePlaceholder: View {
    let hasFailed: Bool

    var body: some View {
      Color(.secondarySystemFill).overlay {
        if hasFailed { Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary) }
      }
    }
  }

  // MARK: Full screen

  private struct ZoomButton<Label: View>: View {
    let image: Image
    let label: String?
    @ViewBuilder let content: Label
    @State private var isOpen = false

    var body: some View {
      Button { isOpen = true } label: { content }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? "Image")
        .accessibilityHint("Opens full screen")
        .fullScreenCover(isPresented: $isOpen) { FullScreenImage(image: image, label: label) }
    }
  }

  private struct FullScreenImage: View {
    let image: Image
    let label: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      ZoomArea {
        image.resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel(label ?? "Image")
      }
      .ignoresSafeArea()
      .background(Color(.systemBackground))
      .overlay(alignment: .topTrailing) {
        Button("Close", systemImage: "xmark") { dismiss() }
          .labelStyle(.iconOnly)
          .buttonStyle(.bordered)
          .buttonBorderShape(.circle)
          .controlSize(.large)
          .padding()
      }
      .accessibilityAction(.escape) { dismiss() }
    }
  }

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
#endif
