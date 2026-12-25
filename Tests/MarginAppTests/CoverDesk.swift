import CoreGraphics
import CoreText
import Foundation
import PDFKit
import PrivateStore
import Testing
import os

@testable import MarginApp
@testable import MarginCore

/// A document with words wherever a test wants them, and the tool that blacks out, as `CoverGesture` holds it. No window.
@MainActor
final class CoverDesk {
  typealias Print = (text: String, x: CGFloat, y: CGFloat)

  let folder: URL
  let model: DocumentModel

  /// - Parameter reader: Stands in for the one of the app, such as one that takes its time.
  init(_ data: Data, name: String = "Lease", reader: (any PageReading)? = nil) throws {
    folder = URL.temporaryDirectory.appending(path: "cover-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: name + ".pdf")
    try data.write(to: file)
    var engines = Engines.real(Keeper(WorkInMemory()))
    if let reader { engines.pages = reader }
    model = DocumentModel(
      OpenedDocument(file: try ReadFile(file), found: FoundWork()), engines: engines, person: Person(engines.keeper),
      outbox: Outbox(in: folder.appending(path: "Outbox")))
  }

  /// One line on each page, all at the same height.
  convenience init(_ lines: String..., name: String = "Lease", spacing: CGFloat = 0, isScan: Bool = false) throws {
    try self.init(Self.pdf(lines.map { [($0, 72, 700)] }, spacing: spacing, isScan: isScan), name: name)
  }

  /// Words of 12 points, each where it is asked to begin.
  static func pdf(_ pages: [[Print]], spacing: CGFloat = 0, isScan: Bool = false) throws -> Data {
    let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
    return try drawn(
      pages.map { page in
        { context in
          for (text, x, y) in page {
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(
              CTLineCreateWithAttributedString(
                NSAttributedString(
                  string: text,
                  attributes: [
                    .init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): spacing,
                  ])), context)
          }
        }
      }, isScan: isScan)
  }

  /// - Parameter isScan: The pages are pictures, three pixels to a point.
  static func drawn(_ pages: [(CGContext) -> Void], isScan: Bool = false) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for draw in pages {
      context.beginPDFPage(nil)
      if isScan {
        let bitmap = try #require(
          CGContext(
            data: nil, width: 1_836, height: 2_376, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        bitmap.scaleBy(x: 3, y: 3)
        bitmap.setFillColor(gray: 1, alpha: 1)
        bitmap.fill(box)
        bitmap.setFillColor(gray: 0, alpha: 1)
        draw(bitmap)
        context.draw(try #require(bitmap.makeImage()), in: box)
      } else {
        draw(context)
      }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  func close() async {
    await model.close()
    try? FileManager.default.removeItem(at: folder)
  }

  func page(_ index: Int) -> Page { model.packet.everyPage[index] }

  func words(_ index: Int = 0) async throws -> [PageWord] {
    page(index).words(among: try await PDFKitReader().words(on: page(index)))
  }

  /// What is black, in the words of the app.
  var black: [String] {
    model.packet.everyPage.flatMap { page in page.marks.compactMap(\.blackout).flatMap(page.words(under:)) }
  }

  // MARK: The tool

  /// From one point to another. Without moving it covers the word that it is on.
  func drag(on index: Int = 0, from start: CGPoint, to end: CGPoint) async throws {
    let words = try await words(index)
    let area = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    let first = try #require(
      WordRange.word(at: start, in: words, within: WordRange.near) ?? WordRange.first(in: area, from: start, of: words))
    let drag = try #require(CoveringDrag(from: first, on: start, among: words))
    model.blackOut(drag.covers(to: end), on: page(index).id)
    try await settle()
  }

  /// Across a whole line.
  func dragLine(on index: Int = 0, at y: CGFloat = 700, to right: CGFloat = 600) async throws {
    try await drag(on: index, from: CGPoint(x: 66, y: y + 4), to: CGPoint(x: right, y: y + 5))
  }

  func click(_ text: String, on index: Int = 0) async throws {
    let word = try #require(try await words(index).first { $0.text == text }, "\(text) is there")
    let middle = CGPoint(x: word.area.midX, y: word.area.midY)
    try await drag(on: index, from: middle, to: middle)
  }

  /// Until every page with black on it was read.
  func settle() async throws {
    try await until("the words are read") { self.model.unread.isEmpty }
  }

  func until(_ what: String, _ isSo: @escaping () -> Bool) async throws {
    for _ in 0..<6_000 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(isSo(), "waited for: \(what)")
  }

  /// Where what is black can still be read, on any page.
  func open() async throws -> [String] {
    let hidden = try await PDFKitReader().hidden(in: model.packet, leaving: model.packet.pages)
    return hidden.places(on: model.packet.pages).filter { place in
      guard let page = model.page(place.page) else { return false }
      return !place.areas.allSatisfy { area in page.blackAreas.contains { $0.hidesPart(of: area) } }
    }.map { "\($0.said) (\($0.text))" }
  }

  /// Covers all that is offered, once.
  func coverWhatIsOffered() async throws {
    try await until("the offer") { self.model.isSaid(SameElsewhere.id) }
    model.messages.end(SameElsewhere.id, .action)
    try await settle()
  }

  // MARK: The last look

  /// What the last look says before a copy leaves, or nil if it has no question.
  ///
  /// - Parameter index: The page that leaves, or nil for all.
  func question(only index: Int? = 1) async throws -> String? {
    model.send(aim: .save, only: index.map { [page($0).id] })
    try await until("the last look") { self.model.sheet != nil && self.model.sheet != .lastLook(.working) }
    guard case .lastLook(let state) = model.sheet else { return nil }
    defer { model.leaveSheet() }
    switch state {
    case .attention(_, let text, true): return text.contains("blacked out") ? text : nil
    case .ready: return nil
    default:
      Issue.record("\(state)")
      return nil
    }
  }
}

extension DocumentModel {
  /// Pages with black that says nothing because they are being read. One that was left out is only read for a copy.
  var unread: [Page.ID] {
    packet.pagesWithBlind.map(\.id).filter { id in page(id).map { texts.text(on: $0) == nil } ?? false }
  }
}

/// The PDF reader of the app, and a page that it can't read or that takes its time, as a scan does.
struct SlowReader: PageReading {
  final class Gate: Sendable {
    private struct State {
      var closed: Set<Int> = []
      var fails: Set<Int> = []
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Whoever wants to read the page waits.
    func close(_ page: Int) { state.withLock { _ = $0.closed.insert(page) } }
    func open() { state.withLock { $0.closed = [] } }
    func fail(_ page: Int) { state.withLock { _ = $0.fails.insert(page) } }

    fileprivate func pass(_ page: Int?) async throws {
      guard let page else { return }
      while state.withLock({ $0.closed.contains(page) }) { try await Task.sleep(for: .milliseconds(4)) }
      if state.withLock({ $0.fails.contains(page) }) { throw PageNotRead() }
    }
  }

  let gate: Gate
  private let real = PDFKitReader()

  init(_ gate: Gate) { self.gate = gate }

  var canStraighten: Bool { false }
  func words(on page: Page) async throws -> [PageWord] {
    try await gate.pass(page.source?.index)
    return try await real.words(on: page)
  }
  func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
  func name(for text: String) -> String { real.name(for: text) }
  func straightened(_ page: Page) async throws -> StraightPage? { nil }
}
