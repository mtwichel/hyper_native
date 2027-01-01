#if os(iOS) || os(macOS)
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// Built-in pictures, and what shows when there is none. built_in_image_test.dart and built-in-image.test.ts have the same.
  /// With XCTest for the same reason as CodeImageTests.
  @MainActor final class BuiltInImageTests: XCTestCase {
    private static func plain(_ color: Color) -> Image {
      Image(decorative: ImageRenderer(content: color.frame(width: 4, height: 2)).cgImage!, scale: 1)
    }

    private let registry: Registry = {
      var registry = Registry()
      registry.image("logo", plain(Color(red: 1, green: 0, blue: 0)))
      registry.image("gone", plain(Color(red: 0, green: 0, blue: 1)))
      return registry
    }()

    /// The size of what is drawn, and whether its middle is red, blue or something else.
    private func look(_ xml: String) throws -> (size: CGSize, color: String) {
      let image = try XCTUnwrap(try rendered(xml, registry: registry, width: 200, scale: 1))
      let start = (image.height / 2 * image.width + image.width / 2) * 4
      let middle = image.pixels[start..<start + 3].map { $0 > 200 }
      let color = middle == [true, false, false] ? "red" : middle == [false, false, true] ? "blue" : "other"
      return (CGSize(width: image.width, height: image.height), color)
    }

    func testABuiltInPictureComesBeforeAnAddress() throws {
      let look = try look("<image asset='logo' src='/a.png' ratio='2'/>")
      XCTAssertEqual(look.color, "red")
      XCTAssertEqual(look.size, CGSize(width: 200, height: 100))
    }

    func testAStandInHasTheSameSize() throws {
      for (attributes, color) in [("fallback-asset='gone'", "blue"), ("fallback-icon='bag'", "other"), ("", "other")] {
        let look = try look("<image asset='nope' ratio='2' shape='rounded' \(attributes)/>")
        XCTAssertEqual(look.color, color)
        XCTAssertEqual(look.size, CGSize(width: 200, height: 100))
      }
    }

    func testAnAvatarHasBoth() throws {
      XCTAssertEqual(try look("<avatar name='Ada' asset='logo' size='large'/>").color, "red")
      XCTAssertEqual(try look("<avatar name='Ada' asset='nope' fallback-asset='gone' size='large'/>").color, "blue")
      XCTAssertEqual(try look("<avatar name='Ada' size='large'/>").color, "other")
    }
  }

  extension CGImage {
    /// Its colors, from the top left.
    var pixels: [UInt8] {
      var bytes = [UInt8](repeating: 0, count: width * height * 4)
      let context = CGContext(
        data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
      return bytes
    }
  }
#endif
