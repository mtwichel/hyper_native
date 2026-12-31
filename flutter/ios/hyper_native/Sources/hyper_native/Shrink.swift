import Foundation
import ImageIO

/// The same as in the SwiftUI client. Nil if the picture is no larger, or can't be read here.
func shrink(_ bytes: Data, type: String, pixels: Int) -> (data: Data, type: String)? {
  guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
  else { return nil }
  let index = CGImageSourceGetPrimaryImageIndex(source)
  guard let about = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
    let width = about[kCGImagePropertyPixelWidth] as? Int, let height = about[kCGImagePropertyPixelHeight] as? Int,
    max(width, height) > pixels
  else { return nil }
  // Never decodes the whole picture if the format can do without, and turns it the right way up.
  let options: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: pixels,
  ]
  guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
  let isPNG = type == "image/png" || about[kCGImagePropertyHasAlpha] as? Bool == true
  let data = NSMutableData()
  guard let destination = CGImageDestinationCreateWithData(data, (isPNG ? "public.png" : "public.jpeg") as CFString, 1, nil)
  else { return nil }
  CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
  return CGImageDestinationFinalize(destination) ? (data as Data, isPNG ? "image/png" : "image/jpeg") : nil
}
