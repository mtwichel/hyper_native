import Foundation
import ImageIO
import UniformTypeIdentifiers

extension PickedFile {
  /// Whether `max-pixels` is for it. A GIF would lose its animation.
  var canShrink: Bool { type.hasPrefix("image/") && type != "image/gif" }

  /// The same picture, with no side longer than `pixels`. Nil if it is no larger, or can't be read here.
  func shrunk(to pixels: Int) async -> PickedFile? {
    // Not on the main actor, since it takes a while.
    await Task.detached { smaller(pixels) }.value
  }

  private func smaller(_ pixels: Int) -> PickedFile? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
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
    let newType = isPNG ? UTType.png : .jpeg
    guard let folder = try? Self.newFolder() else { return nil }
    let newName = renamed(name, from: type, to: newType.preferredMIMEType!)
    let copy = folder.appending(path: newType == .png ? "image.png" : "image.jpg")
    guard let destination = CGImageDestinationCreateWithURL(copy as CFURL, newType.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(destination),
      let size = try? copy.resourceValues(forKeys: [.fileSizeKey]).fileSize
    else { return nil }
    return PickedFile(name: newName, type: newType.preferredMIMEType!, size: size, url: copy)
  }
}

/// A picture's name with the ending of its new type, which is a PNG or a JPEG.
func renamed(_ name: String, from old: String, to new: String) -> String {
  if old == new { return name }
  return (name as NSString).deletingPathExtension + (new == "image/png" ? ".png" : ".jpg")
}
