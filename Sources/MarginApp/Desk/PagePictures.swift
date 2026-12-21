import AppKit
import MarginCore
import MarginUI
import Observation
import SwiftUI

/// The small pictures of pages: for the place at the left, and for a page on the desk until its sharp
/// one is ready.
@MainActor
@Observable
public final class PagePictures {
  /// With the marks on them, for the place at the left.
  public private(set) var strip: [Page.ID: Image] = [:]
  /// Without marks, because the desk draws those itself.
  @ObservationIgnored private var sheets: [Page.ID: (look: Page.Look, picture: CGImage)] = [:]
  @ObservationIgnored private var marked: [Page.ID: [Mark]] = [:]
  /// What was last asked to be drawn on each page. A picture that is drawn later than that is not shown.
  @ObservationIgnored private var wanted: [Page.ID: [Mark]] = [:]
  @ObservationIgnored private var fresh: [Page.ID: Image] = [:]
  @ObservationIgnored private var isPassingOn = false
  @ObservationIgnored private var reader: Task<Void, Never>?
  @ObservationIgnored private var queue: [Page] = []
  @ObservationIgnored private var first: Page.ID?
  @ObservationIgnored private var waitingToMark: [Page.ID: Page] = [:]
  /// Called when a page that had no picture has one now.
  @ObservationIgnored var onSheet: (Page.ID) -> Void = { _ in }
  /// Of the first page, for the list of recent documents.
  @ObservationIgnored public private(set) var cover: Data?
  @ObservationIgnored private var coverOf: (look: Page.Look, marks: [Mark])?
  @ObservationIgnored private var covering: Task<Void, Never>?
  /// Called when it is another one.
  @ObservationIgnored var onCover: () -> Void = {}

  /// How many pixels wide the small ones are. What was drawn larger is as good.
  @ObservationIgnored var width = Int(PagesSize.usual.thumb * 2)
  @ObservationIgnored private var drawnWidth = Int(PagesSize.usual.thumb * 2)
  nonisolated static let coverWidth = 640

  func sheet(of page: Page) -> CGImage? {
    guard let known = sheets[page.id], known.look == page.look else { return nil }
    return known.picture
  }

  /// The picture from before a page was turned, turned as well, until it is drawn again.
  func turnedSheet(of page: Page, from old: Page) -> CGImage? {
    guard let known = sheets[page.id], known.look == old.look else { return nil }
    let turns = (page.turn.count - old.turn.count + 4) % 4
    let before = CGSize(width: known.picture.width, height: known.picture.height)
    let size = turns % 2 == 0 ? before : CGSize(width: before.height, height: before.width)
    guard
      let context = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
        bytesPerRow: 0, space: PagePainter.colours,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.translateBy(x: size.width / 2, y: size.height / 2)
    context.rotate(by: -CGFloat(turns) * .pi / 2)
    context.draw(
      known.picture,
      in: CGRect(
        x: -before.width / 2, y: -before.height / 2, width: before.width, height: before.height))
    return context.makeImage()
  }

  /// - Parameter near: The pages to begin with: the ones the person sees.
  func update(_ pages: [Page], near: Int) {
    first = pages.first?.id
    let ids = Set(pages.map(\.id))
    for id in sheets.keys where !ids.contains(id) { sheets[id] = nil }
    // Those of a thick book would take more memory than they are worth.
    drawnWidth = pages.count > 250 ? min(width, Int(PagesSize.usual.thumb * 2)) : width
    let missing = pages.enumerated().filter { page in
      (sheet(of: page.element)?.width ?? 0) < PagePainter.pictureWidth(of: page.element.size, drawnWidth)
    }
    queue = missing.sorted { abs($0.offset - near) < abs($1.offset - near) }.map(\.element)
    mark(pages.filter { sheet(of: $0) != nil && marked[$0.id] != $0.drawn })
    if !queue.isEmpty, reader == nil { reader = Task { [weak self] in await self?.drawMissing() } }
  }

  private func drawMissing() async {
    while !queue.isEmpty {
      // A handful at a time, so that pages the person went to meanwhile come first again soon.
      let next = Array(queue.prefix(strip.isEmpty ? 4 : 16))
      queue.removeFirst(next.count)
      let drawn = await Task.detached(priority: .userInitiated) { [drawnWidth] in
        next.map { page in
          PagePainter.picture(of: page, width: drawnWidth).map { sheet in
            (sheet: sheet, marked: Self.marked(sheet, with: page))
          }
        }
      }.value
      guard !Task.isCancelled else { return }
      for (page, pictures) in zip(next, drawn) {
        guard let pictures else { continue }
        sheets[page.id] = (page.look, pictures.sheet)
        show(pictures.marked, of: page)
        onSheet(page.id)
      }
    }
    reader = nil
  }

  /// Draws the marks of a page again in a moment, and not for every step of a drag.
  func markSoon(_ page: Page) {
    if waitingToMark.isEmpty {
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self] in
        guard let self else { return }
        let pages = Array(self.waitingToMark.values)
        self.waitingToMark = [:]
        self.mark(pages)
        if let first = pages.first(where: { $0.id == self.first }) { Task { await self.updateCover(first) } }
      }
    }
    waitingToMark[page.id] = page
  }

  /// A few at once, and many apart from the main thread: page numbers change all pages together.
  private func mark(_ pages: [Page]) {
    let sheets = pages.compactMap { page in sheet(of: page).map { (page: page, sheet: $0) } }
    for (page, _) in sheets { wanted[page.id] = page.drawn }
    guard sheets.count > 16 else {
      for (page, sheet) in sheets { show(Self.marked(sheet, with: page), of: page) }
      return
    }
    Task {
      for start in stride(from: 0, to: sheets.count, by: 32) {
        let some = Array(sheets[start..<min(start + 32, sheets.count)])
        let drawn = await Task.detached(priority: .userInitiated) {
          some.map { Self.marked($0.sheet, with: $0.page) }
        }.value
        for ((page, _), picture) in zip(some, drawn) where wanted[page.id] == page.drawn && sheet(of: page) != nil {
          show(picture, of: page)
        }
      }
    }
  }

  private func show(_ picture: CGImage, of page: Page) {
    marked[page.id] = page.drawn
    fresh[page.id] = Image(
      nsImage: NSImage(
        cgImage: picture, size: CGSize(width: picture.width, height: picture.height)))
    passOn()
  }

  /// Draws the marks over the small picture of their page.
  private nonisolated static func marked(_ sheet: CGImage, with page: Page) -> CGImage {
    guard !page.drawn.isEmpty,
      let context = CGContext(
        data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return sheet }
    PagePainter.prepare(context)
    let whole = CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height)
    context.draw(sheet, in: whole)
    context.scaleBy(x: whole.width / page.size.width, y: whole.height / page.size.height)
    page.drawMarks(in: context)
    return context.makeImage() ?? sheet
  }

  /// Hands new pictures over a few at a time. Doing it for each of five hundred would keep the
  /// strip busy with nothing else.
  private func passOn() {
    guard !isPassingOn else { return }
    isPassingOn = true
    let wait: DispatchTimeInterval = strip.count < 12 ? .milliseconds(8) : .milliseconds(120)
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
      guard let self else { return }
      self.isPassingOn = false
      self.strip.merge(self.fresh) { $1 }
      self.fresh = [:]
    }
  }

  /// Draws the first page again for the list of recent documents, if it looks different. Returns
  /// when that is done.
  func updateCover(_ page: Page?) async {
    guard let page else { return }
    if let coverOf, coverOf.look == page.look, coverOf.marks == page.drawn {
      await covering?.value
      return
    }
    coverOf = (page.look, page.drawn)
    let before = covering
    let drawing = Task {
      await before?.value
      cover = await Task.detached(priority: .utility) { Self.cover(of: page) }.value
      onCover()
    }
    covering = drawing
    await drawing.value
  }

  nonisolated static func cover(of page: Page) -> Data? {
    // A strip of paper as long as that would take more memory than it is worth.
    guard page.size.height < page.size.width * 12,
      let sheet = PagePainter.picture(of: page, width: coverWidth),
      let context = CGContext(
        data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    PagePainter.prepare(context)
    context.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
    context.scaleBy(
      x: CGFloat(sheet.width) / page.size.width, y: CGFloat(sheet.height) / page.size.height)
    page.drawMarks(in: context)
    guard let image = context.makeImage() else { return nil }
    // Print is smaller as a PNG, and photos are as a JPEG.
    let picture = NSBitmapImageRep(cgImage: image)
    return [
      picture.representation(using: .png, properties: [:]),
      picture.representation(using: .jpeg, properties: [.compressionFactor: 0.8]),
    ].compactMap { $0 }.min { $0.count < $1.count }
  }

  func stop() {
    reader?.cancel()
    reader = nil
    queue = []
  }

  /// Whether every page has its picture.
  var isComplete: Bool { reader == nil && fresh.isEmpty }
}
