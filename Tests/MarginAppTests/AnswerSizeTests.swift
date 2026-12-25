import CoreText
import DeskKit
import Foundation
import MarginCore
import Testing
import os

@testable import MarginApp

/// Answers are as large as the words that ask for them, as far as there is room.
@Suite("How large answers are")
struct AnswerSizeTests {
  private static let labels = ["Name", "Street", "Telephone", "Email", "Nationality", "Occupation"]

  /// Boxes of some heights below each other, each with its label in front of it, or lines with as much room over them.
  fileprivate func file(_ heights: [CGFloat], labels size: CGFloat, areLines: Bool = false, smallPrint: Int = 0) throws
    -> Data
  {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
      context.textPosition = CGPoint(x: x, y: y)
      let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
      let words = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    context.setLineWidth(0.6)
    var y: CGFloat = 700
    for (height, label) in zip(heights, Self.labels) {
      y -= height + 24
      if areLines {
        context.strokeLineSegments(between: [CGPoint(x: 200, y: y), CGPoint(x: 460, y: y)])
        write(label, 60, y + 2, size)
      } else {
        context.stroke(CGRect(x: 200, y: y, width: 260, height: height))
        write(label, 60, y + height / 2 - size * 0.36, size)
      }
    }
    for line in 0..<smallPrint {
      write(
        "The terms on the back of this sheet are a part of it and were read by whoever hands it in.", 60,
        260 - CGFloat(line) * 9, 7)
    }
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  private func paper(_ heights: [CGFloat], labels size: CGFloat, areLines: Bool = false, smallPrint: Int = 0) throws
    -> Page
  {
    let file = try file(heights, labels: size, areLines: areLines, smallPrint: smallPrint)
    return Packet(try SourceFile(contents: file, from: URL(filePath: "/nowhere/Boxes.pdf"))).pages[0]
  }

  private func written(_ text: String, in blank: FormBlank, on page: Page) throws -> (size: CGFloat, ink: CGRect) {
    let placed = AnswerSetting.placement(of: text, in: blank, on: page)
    guard case .letters(let runs, let size, _)? = placed.place, placed.remainder.isEmpty else {
      throw CocoaError(.coderValueNotFound)
    }
    let ink = runs.reduce(CGRect.null) { all, run in
      let letters = NSAttributedString(
        string: run.text,
        attributes: [.init(kCTFontAttributeName as String): Lettering.font(ofSize: size, blank.look)])
      let bounds = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(letters), .useGlyphPathBounds)
      return all.union(bounds.offsetBy(dx: run.origin.x, dy: run.origin.y))
    }
    return (size, ink)
  }

  @Test(
    "As large as the labels wherever a box has room for it, and never touching its frame", arguments: [9.5, 11, 14])
  func boxes(labels: CGFloat) async throws {
    let heights: [CGFloat] = [10, 12, 14, 17, 22, 30]
    let page = try paper(heights, labels: labels)
    let blanks = try await FormFinder().read(page, isAsked: true).blanks
    try #require(blanks.count == heights.count, "\(blanks.map(\.name))")
    for (blank, height) in zip(blanks, heights) {
      let (size, ink) = try written("HÉqgjpy", in: blank, on: page)
      if height >= labels * 1.3 { #expect(abs(size - labels) <= 0.5, "\(size) in a box of \(height)") }
      #expect(
        blank.area.insetBy(dx: 0, dy: 0.3).contains(CGRect(x: ink.midX, y: ink.minY, width: 1, height: ink.height)),
        "\(ink) in \(blank.area)")
      let capitals = try written("HEN", in: blank, on: page).ink
      if height >= 17 { #expect(abs(capitals.midY - blank.area.midY) < 1, "in the middle of \(height)") }
    }
  }

  @Test("On a line they stand over it, and don't reach the words above", arguments: [9.5, 11, 14])
  func lines(labels: CGFloat) async throws {
    let page = try paper([10, 14, 18, 24], labels: labels, areLines: true)
    let blanks = try await FormFinder().read(page, isAsked: true).blanks
    try #require(blanks.count == 4, "\(blanks.map(\.name))")
    for blank in blanks {
      let (size, ink) = try written("HÉlgjpy", in: blank, on: page)
      #expect(abs(size - labels) <= 0.5)
      #expect(ink.minY > blank.area.minY - 1 && ink.maxY < blank.area.maxY + 2)
    }
  }

  @Test("Whoever clicks before the blanks were found writes as large as afterwards, however much small print there is")
  func early() async throws {
    let page = try paper([22, 22, 22, 22], labels: 11, smallPrint: 20)
    let blanks = try await FormFinder().read(page, isAsked: true).blanks
    let blank = try #require(blanks.first)
    let middle = CGPoint(x: blank.area.midX, y: blank.area.midY)
    let clicked = try #require(try await FormFinder().blank(at: middle, on: page))
    let words = try await PDFKitReader().words(on: page)
    let usual = try #require(words.usualStyle)
    #expect(usual.size == 7, "most of the words are small print")
    #expect(try written("Nora Ellis", in: clicked, on: page).size == 11)
    #expect(try written("Nora Ellis", in: blank, on: page).size == 11)
  }
}

/// Finds the blanks of a page only once it may, as on a slow Mac or a long scan.
private struct LateForms: FormReading {
  private let finder = FormFinder()
  let mayFind = OSAllocatedUnfairLock(initialState: false)

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    while !mayFind.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(20)) }
    return try await finder.read(page, isAsked: isAsked)
  }

  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? {
    try await finder.blank(at: point, on: page)
  }
}

extension WindowTests {
  @Test("What is typed before the blanks of a page are found is as large as what is typed after that")
  func typedTooEarly() async throws {
    let data = try AnswerSizeTests().file([22, 22, 22, 22], labels: 11, smallPrint: 20)
    let file = FileManager.default.temporaryDirectory.appending(path: "early-\(UUID().uuidString).pdf")
    try data.write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    try await Desk.onRunLoop {
      let late = LateForms()
      var engines = Engines.real(Keeper(WorkInMemory()))
      engines.forms = late
      let hand = Hand(engines: engines)
      defer { hand.close() }
      defer { late.mayFind.withLock { $0 = true } }
      try #require(hand.open(file))
      let (model, page) = (hand.model, hand.model.packet.pages[0])
      model.texts.read(page)
      try #require(hand.wait(20) { model.texts.isRead(page) })
      @MainActor func size(_ place: BlankPlace) -> CGFloat? {
        guard case .letters(_, let size, _)? = model.answer(in: place)?.answer?.place else { return nil }
        return size
      }
      model.choose(.fill)
      model.addBlank(at: CGPoint(x: 330, y: 665), on: page)
      try #require(hand.wait(20) { model.activeBlank != nil })
      let early = try #require(model.activeBlank)
      #expect(!model.lookedThrough.isEmpty, "nothing was found yet")
      #expect(model.write("Nora Ellis", in: early) && size(early) == 11)

      late.mayFind.withLock { $0 = true }
      try #require(hand.wait(20) { model.lookedThrough.isEmpty && model.blanks[page.id]?.isEmpty == false })
      let next = try #require(model.allBlanks.first { $0.blank.name == "Street" }?.place)
      #expect(model.write("14 Alder Lane", in: next) && size(next) == 11)
    }
  }
}
