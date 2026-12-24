import AppKit
import DeskKit

/// Writes pictures for a web page. macOS can't write WebP, so `cwebp` does, which has to be installed.
struct WebPicture {
  enum Problem: Error { case noTool, notWritten(String) }

  /// Where the PNG files are that `cwebp` reads.
  let workplace: URL

  /// - Parameters:
  ///   - size: In pixels. As it is if nil.
  ///   - quality: From 0 to 100.
  @MainActor
  func write(_ image: CGImage, to url: URL, size: (width: Int, height: Int)? = nil, quality: Int) throws {
    try write(image, to: url, size: size, quality: quality, most: nil)
  }

  /// As good as it can be in so many bytes, but never worse than what still has sharp letters.
  @MainActor
  func write(_ image: CGImage, to url: URL, size: (width: Int, height: Int)? = nil, most: Int) throws {
    try write(image, to: url, size: size, quality: 86, most: most)
  }

  @MainActor
  private func write(_ image: CGImage, to url: URL, size: (width: Int, height: Int)?, quality: Int, most: Int?) throws {
    let png = workplace.appending(path: UUID().uuidString + ".png")
    try Snapshot.write(size.map { Self.scaled(image, to: $0) } ?? image, to: png)
    defer { try? FileManager.default.removeItem(at: png) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    for quality in stride(from: quality, through: min(quality, 46), by: -4) {
      try convert(png, to: url, quality)
      let count = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
      if count <= most ?? .max { return }
    }
  }

  private func convert(_ png: URL, to url: URL, _ quality: Int) throws {
    let tool = Process()
    tool.executableURL = URL(filePath: "/usr/bin/env")
    // `-sharp_yuv` keeps coloured letters and thin lines from bleeding.
    tool.arguments = [
      "cwebp", "-quiet", "-preset", "text", "-q", String(quality), "-m", "6", "-sharp_yuv", "-metadata", "none",
      png.path, "-o", url.path,
    ]
    try tool.run()
    tool.waitUntilExit()
    // What `env` says if there is no such tool.
    if tool.terminationStatus == 127 { throw Problem.noTool }
    guard tool.terminationStatus == 0 else { throw Problem.notWritten(url.lastPathComponent) }
  }

  private static func scaled(_ image: CGImage, to size: (width: Int, height: Int)) -> CGImage {
    let (width, height) = size
    guard (width, height) != (image.width, image.height),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return image }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage() ?? image
  }
}
