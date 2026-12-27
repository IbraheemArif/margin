import CoreGraphics
import Foundation
import IOSurface
import MarginCore
import MarginUI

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
    draw(job.isUrgent ? .veryHigh : .normal) {
      Self.tile(for: job)
    } finish: { tile in
      if let tile { finish(tile) }
    }
  }

  /// Draws anything that belongs to a page, on the same threads.
  ///
  /// - Parameters:
  ///   - priority: Who comes first while all threads are busy.
  ///   - work: Isn't done if it was cancelled before it began.
  ///   - finish: Isn't called if it was cancelled before it was done.
  @discardableResult
  func draw<Drawn: Sendable>(
    _ priority: Operation.QueuePriority, _ work: @escaping @Sendable () -> Drawn,
    finish: @escaping @MainActor @Sendable (Drawn) -> Void
  ) -> Operation {
    let operation = BlockOperation()
    operation.queuePriority = priority
    operation.addExecutionBlock { [unowned operation] in
      guard !operation.isCancelled else { return }
      let drawn = autoreleasepool(invoking: work)
      guard !operation.isCancelled else { return }
      let isCancelled = Cancelled(operation)
      DispatchQueue.main.async {
        guard !isCancelled.now else { return }
        MainActor.assumeIsolated { finish(drawn) }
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

  /// Nothing new is begun meanwhile, as if every page took very long.
  var isHeld: Bool {
    get { queue.isSuspended }
    set { queue.isSuspended = newValue }
  }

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

  /// What is seen of a page among the small ones, and all of it, without its marks. They are the same picture unless the
  /// page is so long or so wide that only its beginning is seen there.
  static func sheet(of page: Page, width: Int) -> SmallPicture.Sheet? {
    let size = size(of: page, width: width)
    guard let context = small(size.width, size.height) else { return nil }
    context.interpolationQuality = .high
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
    let isWhole = lay(page, on: context)
    page.drawSheet(in: context)
    guard let shown = context.makeImage(), let whole = isWhole ? shown : picture(of: page, width: width) else {
      return nil
    }
    return SmallPicture.Sheet(shown: shown, whole: whole)
  }

  /// Draws the marks of a page over what is seen of it among the small ones.
  static func marked(_ shown: CGImage, with page: Page) -> CGImage {
    // With all colours, also for a tiny one: the Mac draws a picture that has few colours black on another one like it.
    guard !page.drawn.isEmpty, let context = small(shown.width, shown.height) else { return shown }
    context.draw(shown, in: CGRect(x: 0, y: 0, width: shown.width, height: shown.height))
    _ = lay(page, on: context)
    page.drawMarks(in: context)
    guard let marked = context.makeImage() else { return shown }
    return shown.bitsPerPixel == 16 ? tiny(marked) ?? marked : marked
  }

  /// How wide the pictures are that stay of pages that were seen.
  static let tinyWidth = 48

  /// The same picture with so few pixels, and so few colours, that thousands of them take little.
  static func tiny(_ picture: CGImage) -> CGImage? {
    let width = min(tinyWidth, picture.width)
    let height = max((picture.height * width + picture.width / 2) / picture.width, 1)
    guard let context = small(width, height, isTiny: true) else { return nil }
    context.interpolationQuality = .high
    context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }

  /// How much memory the small picture of a page takes, about.
  static func bytes(of page: Page, width: Int) -> Int {
    let size = size(of: page, width: width)
    return size.width * size.height * (page.drawn.isEmpty ? 4 : 8)
  }

  /// In pixels. It fits the paper that is shown, which is a whole number of points high.
  private static func size(of page: Page, width: Int) -> (width: Int, height: Int) {
    (width, max(Int(PageShape.height(page.size.height / max(page.size.width, 1), at: CGFloat(width) / 2)) * 2, 1))
  }

  /// Lays a page on a small picture from its top left corner, as it is read. Returns whether all of it is seen.
  private static func lay(_ page: Page, on context: CGContext) -> Bool {
    let room = CGSize(width: context.width, height: context.height)
    let whole = PageShape.whole(page.size.height / max(page.size.width, 1), filling: room)
    context.translateBy(x: 0, y: room.height - whole.height)
    context.scaleBy(x: whole.width / max(page.size.width, 1), y: whole.height / max(page.size.height, 1))
    return whole == room
  }

  static func small(_ width: Int, _ height: Int, isTiny: Bool = false) -> CGContext? {
    let kind =
      isTiny
      ? CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
      : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: isTiny ? 5 : 8, bytesPerRow: width * (isTiny ? 2 : 4),
      space: colours,
      bitmapInfo: kind)
    context.map(prepare)
    return context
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

  static func surface(_ width: Int, _ height: Int) -> IOSurface? {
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
