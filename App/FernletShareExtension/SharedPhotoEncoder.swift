import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns a shared photo or screenshot into the small JPEG the inbox keeps.
///
/// A share extension has a small memory budget, and a shared original can be tens of megapixels, so
/// the original is never decoded at full size: ImageIO draws a reduced copy straight from the
/// encoded bytes (`CGImageSourceCreateThumbnailAtIndex`, with the orientation applied), and that copy
/// is encoded as JPEG. The copy carries pixels only, so the original's metadata (location, camera,
/// time) does not reach the inbox.
///
/// Pure functions of their input with no shared state, safe to call from an item provider's
/// callback on any thread.
enum SharedPhotoEncoder {
    /// Longest side of the kept copy, in pixels: enough to read a recipe card or a screenshot.
    static let maxPixelSize = 2048
    /// Longest side tried when the first copy comes out over ``maxEncodedBytes``.
    static let fallbackPixelSize = 1280
    /// Largest JPEG handed to the inbox, in bytes (under the app's own photo file limit).
    static let maxEncodedBytes = 4 * 1024 * 1024
    /// Largest shared original read at all, in bytes (R3).
    static let maxSourceBytes = 64 * 1024 * 1024
    /// Largest shared original read at all, in pixels (R3): above any phone camera, below a bomb.
    static let maxSourcePixels = 120_000_000
    /// JPEG quality of the kept copy.
    static let quality = 0.8

    /// The reduced JPEG for `data`, or nil when it is not an image, is too large to read safely, or
    /// cannot be brought under ``maxEncodedBytes``.
    static func jpeg(from data: Data) -> Data? {
        guard !data.isEmpty, data.count <= maxSourceBytes else { return nil }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0, isWithinPixelLimit(source) else { return nil }
        guard let first = encode(source, maxPixelSize: maxPixelSize) else { return nil }
        guard first.count > maxEncodedBytes else { return first }
        guard let smaller = encode(source, maxPixelSize: fallbackPixelSize),
              smaller.count <= maxEncodedBytes else { return nil }
        return smaller
    }

    /// Whether the image's stated size is known and within ``maxSourcePixels``.
    private static func isWithinPixelLimit(_ source: CGImageSource) -> Bool {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return false }
        return width <= maxSourcePixels / height
    }

    /// A JPEG of the image drawn no larger than `maxPixelSize` on its longest side, upright.
    private static func encode(_ source: CGImageSource, maxPixelSize: Int) -> Data? {
        guard maxPixelSize > 0 else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        let output = NSMutableData()
        let type = UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type, 1, nil) else {
            return nil
        }
        let imageOptions = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, imageOptions)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
