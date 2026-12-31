#if os(iOS) || os(macOS)
  import SwiftUI
  import Vision
  import XCTest
  @testable import HyperNative

  /// QR codes and barcodes, read back from what is drawn. CodeImageTest.kt, code_image_test.dart and code-image.test.ts have
  /// the same.
  /// With XCTest, which runs on its own: drawing takes the main actor from tests that wait for something else.
  @MainActor final class CodeImageTests: XCTestCase {
    private func scan(_ image: CGImage?) throws -> [String] {
      let request = VNDetectBarcodesRequest()
      request.symbologies = [.qr, .code128]
      try VNImageRequestHandler(cgImage: XCTUnwrap(image)).perform([request])
      return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    private func escaped(_ value: String) -> String {
      value.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing("'", with: "&apos;")
    }

    func testAQRCodeCanBeReadBack() throws {
      let long = Array(repeating: "gift", count: 60).joined(separator: " ")
      for value in ["1", "https://shop.test/gift/7?a=1&b=2", "Größe 山 👩‍🚀", long] {
        for scheme in [ColorScheme.light, .dark] {
          XCTAssertEqual(try scan(rendered("<code-image value='\(escaped(value))'/>", scheme: scheme)), [value])
        }
      }
    }

    func testABarcodeCanBeReadBack() throws {
      for value in ["123", "1234567890", "Gift-123456", "a1234567b", "~ }{|\"<"] {
        for scheme in [ColorScheme.light, .dark] {
          let xml = "<code-image kind='code-128' value='\(escaped(value))'/>"
          XCTAssertEqual(try scan(rendered(xml, scheme: scheme)), [value])
        }
      }
    }

    func testItIsBlackOnWhiteAndSharpAtAnySize() throws {
      for (width, scale) in [(97, 1), (200, 2), (251, 3), (600, 2)] as [(CGFloat, CGFloat)] {
        for kind in ["qr", "code-128"] {
          let image = try XCTUnwrap(
            try rendered("<code-image kind='\(kind)' value='Gift-1'/>", width: width, scale: scale, scheme: .dark))
          let center = image.height / 2 * image.width + image.width / 2
          XCTAssertEqual(Set(image.pixels[(center - 40) * 4..<(center + 40) * 4]), [0, 255])
        }
      }
    }

    func testABarcodeIsTheOneThatOtherEncodersMake() {
      XCTAssertEqual(
        Code(.code128, "Gift-123456")?.rows[0].map { $0 ? "1" : "0" }.joined(),
        "11010010000110100010001000011010010110000100100111101001001101110010111011110101100111001000101100011100010110111100100101100011101011"
      )
    }

    func testAValueThatDoesNotFitGivesNothing() {
      XCTAssertEqual(Code(.qr, String(repeating: "x", count: 2331))?.rows.count, 177)
      for (kind, value) in [
        (.qr, ""), (.qr, String(repeating: "x", count: 2332)), (.code128, "é"), (.code128, String(repeating: "x", count: 81)),
      ] as [(CodeKind, String)] {
        XCTAssertNil(Code(kind, value))
      }
      XCTAssertNil(CodeKind(rawValue: "aztec"))
    }
  }
#endif
