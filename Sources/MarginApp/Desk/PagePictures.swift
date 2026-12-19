import AppKit
import MarginCore
import MarginUI
import Observation
import SwiftUI

/// The small pictures of pages: for the strip at the left, for the margin, and for a page on the
/// desk until its sharp one is ready.
@MainActor
@Observable
public final class PagePictures {
  /// With the marks on them, for the strip and the margin.
  public private(set) var strip: [Page.ID: Image] = [:]
  /// Without marks, because the desk draws those itself.
  @ObservationIgnored private var sheets: [Page.ID: (look: Page.Look, picture: CGImage)] = [:]
  @ObservationIgnored private var marked: [Page.ID: [Mark]] = [:]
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

  nonisolated static let width = Int(Measure.thumb * 2)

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
    let missing = pages.enumerated().filter { sheet(of: $0.element) == nil }
    queue = missing.sorted { abs($0.offset - near) < abs($1.offset - near) }.map(\.element)
    for page in pages where sheet(of: page) != nil && marked[page.id] != page.marks { mark(page) }
    if !queue.isEmpty, reader == nil { reader = Task { [weak self] in await self?.drawMissing() } }
  }

  private func drawMissing() async {
    while !queue.isEmpty {
      // A handful at a time, so that pages the person went to meanwhile come first again soon.
      let next = Array(queue.prefix(strip.isEmpty ? 4 : 16))
      queue.removeFirst(next.count)
      let drawn = await Task.detached(priority: .userInitiated) {
        next.map { PagePainter.picture(of: $0, width: Self.width) }
      }.value
      guard !Task.isCancelled else { return }
      for (page, picture) in zip(next, drawn) {
        guard let picture else { continue }
        sheets[page.id] = (page.look, picture)
        mark(page)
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
        for page in self.waitingToMark.values {
          self.mark(page)
          if page.id == self.first { Task { await self.updateCover(page) } }
        }
        self.waitingToMark = [:]
      }
    }
    waitingToMark[page.id] = page
  }

  /// Draws the marks over the small picture of their page.
  private func mark(_ page: Page) {
    guard let sheet = sheet(of: page) else { return }
    marked[page.id] = page.marks
    var picture = sheet
    if !page.marks.isEmpty,
      let context = CGContext(
        data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    {
      PagePainter.prepare(context)
      let whole = CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height)
      context.draw(sheet, in: whole)
      context.scaleBy(
        x: whole.width / page.size.width, y: whole.height / page.size.height)
      page.drawMarks(in: context)
      picture = context.makeImage() ?? sheet
    }
    fresh[page.id] = Image(
      nsImage: NSImage(
        cgImage: picture, size: CGSize(width: picture.width, height: picture.height)))
    passOn()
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

  /// Draws the first page again for the list of recent documents, if it looks different.
  func updateCover(_ page: Page?) async {
    guard let page else { return }
    if let coverOf, coverOf.look == page.look, coverOf.marks == page.marks { return }
    coverOf = (page.look, page.marks)
    cover = await Task.detached(priority: .utility) { Self.cover(of: page) }.value
  }

  nonisolated static func cover(of page: Page) -> Data? {
    let width = 640
    guard let sheet = PagePainter.picture(of: page, width: width),
      let context = CGContext(
        data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    PagePainter.prepare(context)
    context.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
    context.scaleBy(
      x: CGFloat(sheet.width) / page.size.width, y: CGFloat(sheet.height) / page.size.height)
    page.drawMarks(in: context)
    return context.makeImage().flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
  }

  func stop() {
    reader?.cancel()
    reader = nil
    queue = []
  }

  /// Whether every page has its picture.
  var isComplete: Bool { reader == nil && fresh.isEmpty }
}
