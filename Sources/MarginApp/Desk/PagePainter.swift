import CoreGraphics
import Foundation
import IOSurface
import MarginCore

/// A finished picture of a part of a page, in memory the screen can read without another copy.
struct PaintedTile: @unchecked Sendable {
  // Nothing writes to it after it was painted.
  let surface: IOSurface
}

/// Draws pages away from the main thread.
final class PagePainter: Sendable {
  /// What to draw, and how urgently.
  struct Job: Sendable {
    var page: Page
    /// Of the whole page at this size.
    var pixels: (width: Int, height: Int)
    /// The part to draw, in pixels from the top left.
    var area: CGRect
    var isUrgent = true
  }

  private let queue = OperationQueue()

  init() {
    // PDFKit draws one page of a file at a time for each copy of it that is open, and the core keeps
    // three. A fourth thread would only wait for memory.
    queue.maxConcurrentOperationCount = 3
    queue.qualityOfService = .userInteractive
  }

  /// `finish` isn't called if it was cancelled before it was done.
  @discardableResult
  func paint(_ job: Job, finish: @escaping @MainActor @Sendable (PaintedTile) -> Void) -> Operation {
    let operation = BlockOperation()
    operation.queuePriority = job.isUrgent ? .veryHigh : .normal
    operation.addExecutionBlock { [unowned operation] in
      guard !operation.isCancelled, let tile = Self.tile(for: job), !operation.isCancelled else {
        return
      }
      let isCancelled = Cancelled(operation)
      DispatchQueue.main.async {
        guard !isCancelled.now else { return }
        MainActor.assumeIsolated { finish(tile) }
      }
    }
    queue.addOperation(operation)
    return operation
  }

  private struct Cancelled: @unchecked Sendable {
    // Reading whether an operation was cancelled is safe from any thread.
    private let operation: Operation
    init(_ operation: Operation) { self.operation = operation }
    var now: Bool { operation.isCancelled }
  }

  /// Waits until everything asked for is drawn. For tests and pictures of the window.
  func finish() { queue.waitUntilAllOperationsAreFinished() }

  // MARK: Drawing

  static func tile(for job: Job) -> PaintedTile? {
    let (width, height) = (Int(job.area.width), Int(job.area.height))
    guard width > 0, height > 0, let surface = surface(width, height) else { return nil }
    surface.lock(options: [], seed: nil)
    defer { surface.unlock(options: [], seed: nil) }
    guard
      let context = CGContext(
        data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: surface.bytesPerRow, space: colours,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    prepare(context)
    context.translateBy(x: -job.area.minX, y: job.area.maxY - CGFloat(job.pixels.height))
    draw(job.page, in: context, pixels: job.pixels)
    context.flush()
    return PaintedTile(surface: surface)
  }

  /// A small picture of a page, without its marks.
  static func picture(of page: Page, width: Int) -> CGImage? {
    let width = pictureWidth(of: page.size, width)
    let height = max(Int((CGFloat(width) * page.size.height / page.size.width).rounded()), 1)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colours,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    prepare(context)
    context.interpolationQuality = .high
    draw(page, in: context, pixels: (width, height))
    return context.makeImage()
  }

  /// How wide the small picture of a page is when it is asked for at `width`. One of a page far taller than wide, such
  /// as a receipt or a scroll, has fewer pixels across, so that it is at most four times as tall: otherwise it would take
  /// a hundred megabytes, and more than the screen can show at once.
  static func pictureWidth(of size: CGSize, _ width: Int) -> Int {
    let narrowest = CGFloat(width) * 4 * size.width / max(size.height, 1)
    return max(min(width, Int(narrowest.rounded(.down))), 1)
  }

  static let colours = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  static func prepare(_ context: CGContext) {
    // Smoothing would make letters fatter here than they are in print and in the copy.
    context.setAllowsFontSmoothing(false)
    context.setShouldSubpixelPositionFonts(true)
  }

  private static func draw(
    _ page: Page, in context: CGContext, pixels: (width: Int, height: Int)
  ) {
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(context.boundingBoxOfClipPath)
    context.scaleBy(
      x: CGFloat(pixels.width) / page.size.width, y: CGFloat(pixels.height) / page.size.height)
    page.drawSheet(in: context)
  }

  private static func surface(_ width: Int, _ height: Int) -> IOSurface? {
    let rowBytes = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4)
    guard
      let surface = IOSurface(properties: [
        .width: width, .height: height, .bytesPerElement: 4, .bytesPerRow: rowBytes,
        .pixelFormat: 0x4247_5241,  // BGRA
      ])
    else { return nil }
    if let colours = colours.copyPropertyList() {
      IOSurfaceSetValue(surface, kIOSurfaceColorSpace, colours)
    }
    return surface
  }
}
