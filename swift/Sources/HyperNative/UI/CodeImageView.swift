#if os(iOS) || os(macOS)
  import CoreImage
  import SwiftUI

  enum CodeKind: String {
    case qr
    case code128 = "code-128"

    /// How many light modules must be around it for a scanner to find it.
    var quiet: Int { self == .qr ? 4 : 10 }
  }

  /// A QR code or a barcode, always dark on light, since many scanners can't read it the other way.
  struct CodeImageView: View {
    let node: Node

    var body: some View {
      let name = node.string("kind") ?? "qr"
      if let kind = CodeKind(rawValue: name), let code = Code(kind, node.string("value") ?? "") {
        let label = node.string("label") ?? ""
        drawing(kind) { context, size in
          let path = code.path(in: size, scale: context.environment.displayScale)
          context.fill(path, with: .color(.black), style: FillStyle(antialiased: false))
        }
        .background(.white)
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(label.isEmpty ? (kind == .qr ? node.words.qrCode : node.words.barcode) : label)
      } else {
        #if DEBUG
          let message = "<code-image> can't draw its value as \(name)"
          Text(verbatim: message).font(.caption.monospaced()).foregroundStyle(.orange).onAppear { warn(message) }
        #endif
      }
    }

    @ViewBuilder private func drawing(_ kind: CodeKind, _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
      switch kind {
      case .qr: Canvas(renderer: draw).aspectRatio(1, contentMode: .fit).frame(maxWidth: 280)
      case .code128: Canvas(renderer: draw).padding(.vertical, 8).frame(height: 96).frame(maxWidth: 400)
      }
    }
  }

  /// Rows of modules, where true is dark. A barcode has one row.
  struct Code {
    let kind: CodeKind
    let rows: [[Bool]]

    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Nil if the value doesn't fit in this kind of code. A barcode holds printable ASCII only.
    init?(_ kind: CodeKind, _ value: String) {
      if value.isEmpty { return nil }
      if kind == .code128, value.utf8.count > 80 || !value.utf8.allSatisfy({ (32...126).contains($0) }) { return nil }
      let filter = CIFilter(name: kind == .qr ? "CIQRCodeGenerator" : "CICode128BarcodeGenerator")
      filter?.setValue(Data(value.utf8), forKey: "inputMessage")
      if kind == .qr { filter?.setValue("M", forKey: "inputCorrectionLevel") }
      guard let image = filter?.outputImage else { return nil }
      let (width, height) = (Int(image.extent.width), Int(image.extent.height))
      var bytes = [UInt8](repeating: 255, count: width * height * 4)
      Self.context.render(image, toBitmap: &bytes, rowBytes: width * 4, bounds: image.extent, format: .RGBA8, colorSpace: nil)
      let pixels = (0..<height).map { y in (0..<width).map { x in bytes[(y * width + x) * 4] < 128 } }
      // Without the margins that it comes with.
      let dark = pixels.filter { $0.contains(true) }
      guard let first = dark.compactMap({ $0.firstIndex(of: true) }).min(),
        let last = dark.compactMap({ $0.lastIndex(of: true) }).max()
      else { return nil }
      self.kind = kind
      rows = (kind == .qr ? dark : [dark[0]]).map { Array($0[first...last]) }
    }

    /// Its dark parts, with whole pixels for each module if there is room, so that it is sharp.
    func path(in size: CGSize, scale: CGFloat) -> Path {
      let columns = CGFloat(rows[0].count)
      let quiet = CGFloat(kind.quiet * 2)
      let isBarcode = kind == .code128
      var pixels = size.width * scale / (columns + quiet)
      if !isBarcode { pixels = min(pixels, size.height * scale / (CGFloat(rows.count) + quiet)) }
      let unit = (pixels >= 1 ? pixels.rounded(.down) : pixels) / scale
      func start(_ length: CGFloat, _ count: CGFloat) -> CGFloat { ((length - count * unit) / 2 * scale).rounded() / scale }
      let (left, top) = (start(size.width, columns), isBarcode ? 0 : start(size.height, CGFloat(rows.count)))
      var path = Path()
      for (y, row) in rows.enumerated() {
        var x = 0
        while x < row.count {
          let end = row[x...].firstIndex { $0 != row[x] } ?? row.count
          if row[x] {
            path.addRect(
              CGRect(
                x: left + CGFloat(x) * unit, y: top + CGFloat(y) * unit, width: CGFloat(end - x) * unit,
                height: isBarcode ? size.height : unit))
          }
          x = end
        }
      }
      return path
    }
  }
#endif
