import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture that can be a page: a photo, or a scan after straightening.
///
/// It is always made anew from pixels, so it has none of what cameras write into their files, such
/// as where a photo was taken.
public final class PagePicture: Sendable {
  /// A PNG or JPEG file. Keep it with the saved work, which only mentions its digest.
  public let data: Data
  public let digest: ContentDigest
  let image: CGImage

  /// Reads a photo or any other picture file that macOS knows, turned the way it was taken.
  public convenience init(reading file: Data) throws {
    guard file.count <= Limits.fileBytes else { throw Problem.fileTooLarge }
    guard let source = CGImageSourceCreateWithData(file as CFData, nil),
      let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = facts[kCGImagePropertyPixelWidth] as? Int,
      let height = facts[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
    else { throw Problem.unreadablePicture }
    let (pixels, isTooMany) = width.multipliedReportingOverflow(by: height)
    guard !isTooMany, pixels <= Limits.pictureFilePixels else { throw Problem.pictureTooLarge }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), Limits.keptPictureSide),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw Problem.unreadablePicture }
    try self.init(image)
  }

  /// Takes a finished picture, such as a straightened page.
  public convenience init(_ picture: CGImage) throws {
    guard picture.width * picture.height <= Limits.pictureFilePixels else {
      throw Problem.pictureTooLarge
    }
    let flat = try Self.flattened(picture)
    // Print and line drawings are smaller as PNG and stay exact, photos are smaller as JPEG.
    let files = [UTType.png, .jpeg].compactMap { Self.file(of: flat, as: $0) }
    guard let smallest = files.min(by: { $0.count < $1.count }) else {
      throw Problem.unreadablePicture
    }
    try self.init(stored: smallest)
  }

  /// Takes back what `data` gave before.
  init(stored data: Data) throws {
    guard data.count <= Limits.fileBytes, let provider = CGDataProvider(data: data as CFData) else {
      throw Problem.unreadablePicture
    }
    // Made this way, and not with ImageIO, a JPEG goes into a copy as it is.
    let image =
      data.starts(with: [0xFF, 0xD8])
      ? CGImage(
        jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
        intent: .defaultIntent)
      : CGImage(
        pngDataProviderSource: provider, decode: nil, shouldInterpolate: true,
        intent: .defaultIntent)
    guard let image, image.width > 0, image.height > 0 else { throw Problem.unreadablePicture }
    guard max(image.width, image.height) <= Limits.keptPictureSide else {
      throw Problem.pictureTooLarge
    }
    self.data = data
    self.image = image
    digest = ContentDigest(of: data)
  }

  /// The size of a page for it: as large as fits on letter paper, upright or on its side.
  public var pageSize: CGSize {
    let (width, height) = (CGFloat(image.width), CGFloat(image.height))
    let paper = width > height ? CGSize(width: 792, height: 612) : CGSize(width: 612, height: 792)
    let scale = min(paper.width / width, paper.height / height)
    // A very long and narrow one would otherwise end up thinner than a page can be.
    return CGSize(width: max(width * scale, 1), height: max(height * scale, 1))
  }

  /// On white, because a page has nothing behind it, and no larger than is worth keeping.
  private static func flattened(_ picture: CGImage) throws -> CGImage {
    let scale = min(
      1, CGFloat(Limits.keptPictureSide) / CGFloat(max(picture.width, picture.height)))
    let width = max(1, Int(CGFloat(picture.width) * scale))
    let height = max(1, Int(CGFloat(picture.height) * scale))
    let isGrey = picture.colorSpace?.model == .monochrome
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: isGrey ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: isGrey
          ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Problem.unreadablePicture }
    let area = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(area)
    context.interpolationQuality = .high
    context.draw(picture, in: area)
    guard let flat = context.makeImage() else { throw Problem.unreadablePicture }
    return flat
  }

  private static func file(of picture: CGImage, as type: UTType) -> Data? {
    let data = NSMutableData()
    guard
      let target = CGImageDestinationCreateWithData(
        data, type.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(
      target, picture, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    return CGImageDestinationFinalize(target) ? data as Data : nil
  }
}
