import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Page numbers and a watermark: one thing each, kept with the work, and on every page that should have them.
struct PageLabelsTests {
  let folder: TemporaryFolder
  var packet: Packet

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["A", "B", "C", "D", "E"]).data))
  }

  private func numbers(_ change: (inout PageNumbers) -> Void = { _ in }) -> PageLabels {
    var numbers = PageNumbers()
    change(&numbers)
    return PageLabels(numbers: numbers)
  }

  private var shown: [String?] { packet.pages.map { $0.number?.note?.text } }

  @Test func writesEachKindOfNumber() {
    let numbers = PageNumbers(words: "Lease · page {n} of {total}")
    #expect(numbers.text(3, of: 9) == "Lease · page 3 of 9")
    #expect(PageNumbers.Numerals.romanLower.write(14) == "xiv")
    #expect(PageNumbers.Numerals.romanUpper.write(1999) == "MCMXCIX")
    #expect(PageNumbers.Numerals.letters.write(1) == "a" && PageNumbers.Numerals.letters.write(28) == "bb")
    // Where there is no such number, it is written as it is.
    #expect(PageNumbers.Numerals.romanUpper.write(0) == "0" && PageNumbers.Numerals.letters.write(-2) == "-2")
    #expect(!PageNumbers(words: "  ").saysSomething && PageNumbers(words: "Draft").saysSomething)
  }

  @Test mutating func putsANumberOnEveryPageInOneStep() throws {
    packet.setLabels(numbers { $0.words = "Page {n} of {total}" }, named: "Add Page Numbers")
    #expect(shown == (1...5).map { "Page \($0) of 5" })
    #expect(packet.pages.allSatisfy { $0.marks.isEmpty && $0.drawn.first == $0.number })
    #expect(packet.undoName == "Add Page Numbers")
    packet.undo()
    #expect(shown.allSatisfy { $0 == nil } && packet.labels.isEmpty)
    packet.redo()
    #expect(shown[4] == "Page 5 of 5")
    // The same page keeps the same identity, so that the window changes what it shows.
    let id = packet.pages[0].number?.id
    packet.setLabels(numbers { $0.words = "{n}" }, named: "Change Page Numbers")
    #expect(packet.pages[0].number?.id == id && shown[0] == "1")
  }

  @Test(arguments: [
    CGSize(width: 612, height: 792), CGSize(width: 595, height: 842), CGSize(width: 842, height: 595),
    CGSize(width: 300, height: 420),
  ])
  func standsWhereItIsPut(size: CGSize) throws {
    let file = try folder.open(
      RawPDF.page("/MediaBox [0 0 \(size.width) \(size.height)]").data, as: "\(size.width).pdf")
    var packet = Packet(file)
    try packet.insert(file, at: 1)
    let pages = packet.pages
    for edge in [LabelPlace.Edge.top, .bottom] {
      for side in LabelPlace.Side.allCases {
        packet.trial = numbers { $0.place = LabelPlace(edge: edge, side: side, distance: 20) }
        for (index, page) in packet.pages.enumerated() {
          let frame = try #require(page.number?.frame)
          // At the bottom the letters are that far, and not the room under them.
          #expect(edge == .top ? abs(frame.maxY - (size.height - 20)) < 0.01 : abs(frame.minY - 16) < 0.01)
          // The first page is a right-hand one, as in a book.
          let isRight = index % 2 == 0
          let goesRight = side == .right || side == .outside && isRight || side == .inside && !isRight
          let goesLeft = side == .left || side == .outside && !isRight || side == .inside && isRight
          if goesRight {
            #expect(abs(frame.maxX - (size.width - 20)) < 0.01, "\(side) on \(index)")
          } else if goesLeft {
            #expect(abs(frame.minX - 20) < 0.01, "\(side) on \(index)")
          } else {
            #expect(abs(frame.midX - size.width / 2) < 0.01)
          }
        }
      }
    }
    #expect(packet.pages.map(\.id) == pages.map(\.id))
  }

  @Test mutating func numbersOnlyThePagesThatAreChosen() {
    packet.trial = numbers { $0.pages = LabelPages(.allButFirst) }
    // As in Word: the first page has none, and the second one is 2.
    #expect(shown == [nil, "2", "3", "4", "5"])
    packet.trial = numbers { $0.pages = LabelPages(.range, from: 3, to: 4) }
    #expect(shown == [nil, nil, "3", "4", nil])
    packet.trial = numbers { $0.pages = LabelPages(.range, from: 2) }
    #expect(shown == [nil, "2", "3", "4", "5"])
    packet.trial = numbers { $0.pages = LabelPages(.odd) }
    #expect(shown == ["1", nil, "3", nil, "5"])
    packet.trial = numbers { $0.pages = LabelPages(.even) }
    #expect(shown == [nil, "2", nil, "4", nil])
    // A chapter that begins at 12.
    packet.trial = numbers {
      ($0.pages, $0.start, $0.words) = (LabelPages(.range, from: 3), 12, "{n} of {total}")
    }
    #expect(shown == [nil, nil, "12 of 14", "13 of 14", "14 of 14"])
    packet.trial = numbers { ($0.numerals, $0.start) = (.romanLower, nil) }
    #expect(shown == ["i", "ii", "iii", "iv", "v"])
  }

  @Test mutating func followsWhenPagesAreMovedAddedOrLeftOut() throws {
    packet.setLabels(numbers { $0.words = "{n}/{total}" }, named: "Add Page Numbers")
    let ids = packet.pages.map(\.id)
    packet.move(ids[4], to: 0)
    #expect(packet.pages[0].id == ids[4] && shown == ["1/5", "2/5", "3/5", "4/5", "5/5"])
    try packet.takeOut([ids[1]])
    #expect(shown == ["1/4", "2/4", "3/4", "4/4"])
    // Unless the pages that are left out count as well.
    packet.setLabels(
      numbers { ($0.words, $0.pages) = ("{n}/{total}", LabelPages(countsLeftOut: true)) }, named: "Change Page Numbers")
    #expect(shown == ["1/5", "2/5", "4/5", "5/5"])
    try packet.insert(try folder.open(RawPDF.pages(["X"]).data, as: "x.pdf"), at: 0)
    #expect(shown == ["1/6", "2/6", "3/6", "5/6", "6/6"])
    try packet.delete(pages: [packet.pages[0].id])
    #expect(shown == ["1/5", "2/5", "4/5", "5/5"])
    packet.turn([packet.pages[0].id])
    let turned = packet.pages[0]
    let middle = try #require(turned.number?.frame.midX)
    #expect(turned.size.width > turned.size.height && abs(middle - 396) < 0.01)
    // Undo takes back what was done to the pages, and the numbers follow that too.
    packet.undo()
    packet.undo()
    #expect(shown == ["1/6", "2/6", "3/6", "5/6", "6/6"])
  }

  @Test mutating func whatIsTriedIsNeitherKeptNorAStep() {
    packet.trial = numbers()
    #expect(shown.allSatisfy { $0 != nil } && !packet.canUndo && packet.savedWork.version < 5)
    packet.trial = nil
    #expect(shown.allSatisfy { $0 == nil })
  }

  @Test mutating func aWatermarkLiesAcrossOrStraight() throws {
    var watermark = Watermark(words: "DRAFT")
    packet.setLabels(PageLabels(watermark: watermark), named: "Add Watermark")
    let page = packet.pages[0]
    let across = try #require(page.watermark?.stamp)
    #expect(across.angle > 0.8 && abs(across.strength - 0.12) < 0.001 && page.watermark?.ink == .black)
    #expect(abs(across.rect.midX - 306) < 0.01 && abs(across.rect.midY - 396) < 0.01)
    #expect(page.label(at: CGPoint(x: 306, y: 396)) == .watermark && page.label(at: CGPoint(x: 90, y: 700)) == nil)
    (watermark.isAcross, watermark.look.size, watermark.strength) = (false, 48, 0.3)
    watermark.place = LabelPlace(edge: .top, side: .left, distance: 30)
    watermark.pages = LabelPages(.odd)
    watermark.look.ink = .blue
    packet.setLabels(PageLabels(watermark: watermark), named: "Change Watermark")
    let straight = try #require(packet.pages[0].watermark?.stamp)
    #expect(straight.angle == 0 && straight.strength == 0.3 && packet.pages[0].watermark?.ink == .blue)
    #expect(abs(straight.rect.minX - 30) < 0.01 && abs(straight.rect.maxY - 762) < 0.01)
    #expect(packet.pages.map { $0.watermark != nil } == [true, false, true, false, true])
    // Both at once, the watermark under the number.
    packet.setLabels(PageLabels(numbers: PageNumbers(), watermark: watermark), named: "Add Page Numbers")
    #expect(packet.pages[0].drawn.map(\.id) == [packet.pages[0].watermark?.id, packet.pages[0].number?.id])
  }

  // MARK: Kept

  @Test mutating func isKeptWithTheWork() throws {
    let plain = try packet.savedWork.data()
    #expect(packet.savedWork.version == 1 && !String(decoding: plain, as: UTF8.self).contains("labels"))
    var labels = numbers { ($0.words, $0.start, $0.look.font) = ("Page {n}", 3, "Georgia") }
    labels.watermark = Watermark(words: "COPY", isAcross: false)
    packet.setLabels(labels, named: "Add Page Numbers")
    let data = try packet.savedWork.data()
    let work = try SavedWork(reading: data)
    #expect(work.version == 5)
    let back = try Packet(restoring: work, files: [packet.sources[0]])
    #expect(back.labels == labels && back.pages.map(\.number) == packet.pages.map(\.number) && !back.canUndo)
    #expect(try back.savedWork.data() == data)
    // A version that doesn't know about them would leave them out without a word, and is told that it can't.
    #expect(SavedWork.currentVersion == 5)
  }

  /// Work that version 6.1 kept opens as it was: what it put on the pages are marks, and stay marks.
  @Test mutating func opensWorkOfEarlierVersionsUnchanged() throws {
    let page = packet.pages[0]
    try packet.add(Mark(.stamp(.across(page.size, "DRAFT")), ink: .black), to: page.id)
    try packet.add(Mark.text("1", at: CGPoint(x: 300, y: 40), on: page), to: page.id)
    let data = try packet.savedWork.data()
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(object["version"] as? Int == 3 && object["labels"] == nil)
    let back = try Packet(restoring: SavedWork(reading: data), files: [packet.sources[0]])
    #expect(back.labels.isEmpty && back.pages[0].marks == packet.pages[0].marks && back.pages[0].number == nil)
    #expect(try back.savedWork.data() == data)
  }

  @Test(arguments: [
    #"{"numbers": {"words": "{n}", "numerals": "arabic", "place": {"edge": "bottom", "side": "centre", "distance": 36}, "pages": {"kind": "all", "from": 1, "countsLeftOut": false}, "look": {"size": 0, "ink": "black", "isBold": false, "hasGround": false, "matchesPage": false}}}"#,
    #"{"numbers": {"words": "{n}", "numerals": "arabic", "place": {"edge": "bottom", "side": "centre", "distance": 99999}, "pages": {"kind": "all", "from": 1, "countsLeftOut": false}, "look": {"size": 10, "ink": "black", "isBold": false, "hasGround": false, "matchesPage": false}}}"#,
    #"{"watermark": {"words": "X", "isAcross": true, "strength": 4, "place": {"edge": "middle", "side": "centre", "distance": 36}, "pages": {"kind": "all", "from": 1, "countsLeftOut": false}, "look": {"ink": "black", "isBold": true, "hasGround": false, "matchesPage": false}}}"#,
    #"{"numbers": {"words": "{n}", "numerals": "fancy", "place": {"edge": "bottom", "side": "centre", "distance": 36}, "pages": {"kind": "all", "from": 1, "countsLeftOut": false}, "look": {"size": 10, "ink": "black", "isBold": false, "hasGround": false, "matchesPage": false}}}"#,
  ])
  func refusesLabelsThatCantBe(labels: String) throws {
    var object = try #require(try JSONSerialization.jsonObject(with: packet.savedWork.data()) as? [String: Any])
    object["labels"] = try JSONSerialization.jsonObject(with: Data(labels.utf8))
    object["version"] = 5
    let data = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: Problem.self) { try Packet(restoring: SavedWork(reading: data), files: [packet.sources[0]]) }
  }

  // MARK: In the copy

  @Test mutating func areRealTextInTheCopyInTheirFont() throws {
    var labels = numbers { ($0.words, $0.look.font, $0.look.size) = ("Page {n} of {total}", "Georgia", 11) }
    labels.watermark = Watermark(words: "DRAFT")
    packet.setLabels(labels, named: "Add Page Numbers")
    let copy = try Export.data(for: packet.pages)
    let document = try #require(PDFDocument(data: copy))
    #expect(document.pageCount == 5 && !Export.hasPictures(packet.pages))
    for index in 0..<5 {
      let page = try #require(document.page(at: index))
      #expect(page.string?.contains("Page \(index + 1) of 5") == true && page.string?.contains("DRAFT") == true)
      let found = try #require(document.findString("Page \(index + 1) of 5", withOptions: []).first)
      #expect(found.pages.first == page)
      let font = found.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
      #expect(font?.fontName.contains("Georgia") == true && abs((font?.pointSize ?? 0) - 11) < 0.01)
      // Under the words, where it was put.
      let bounds = found.bounds(for: page)
      #expect(abs(bounds.midX - 306) < 4 && bounds.minY > 28 && bounds.maxY < 56)
    }
  }

  @Test mutating func aBlackAreaCoversTheNumberAndShowsNothingOfIt() throws {
    packet.setLabels(numbers { $0.look.hasGround = true }, named: "Add Page Numbers")
    let number = try #require(packet.pages[0].number?.frame)
    let black = number.insetBy(dx: -10, dy: -6)
    try packet.add(.blackout(black), to: packet.pages[0].id)
    let copy = try Export.data(for: packet.pages)
    #expect(Export.isPicturesOnly(packet.pages))
    let picture = try Pixels(storedOn: 1, of: copy)
    let scale = CGFloat(picture.width) / packet.pages[0].size.width
    for row in Int(black.minY * scale + 2)..<Int(black.maxY * scale - 2) {
      for column in Int(black.minX * scale + 2)..<Int(black.maxX * scale - 2) {
        #expect(picture.isBlack(column, row), "white ground or number at \(column), \(row)")
      }
    }
    // The other pages show theirs.
    let other = try Pixels(storedOn: 2, of: copy)
    let frame = try #require(packet.pages[1].number?.frame)
    let dark = (Int(frame.minY * scale)..<Int(frame.maxY * scale)).contains { row in
      (Int(frame.minX * scale)..<Int(frame.maxX * scale)).contains { other[$0, row].allSatisfy { $0 < 90 } }
    }
    #expect(dark)
  }

  @Test func aScanGetsANumberOnWhite() throws {
    var packet = try Packet([PagePicture(PagesTests.picture(300, 400))])
    var numbers = PageNumbers(words: "Page {n}")
    numbers.look.hasGround = true
    packet.setLabels(PageLabels(numbers: numbers), named: "Add Page Numbers")
    let mark = try #require(packet.pages[0].number)
    #expect(mark.note?.ground == .white)
    let page = packet.pages[0]
    let pixels = try Pixels(width: Int(page.size.width), height: Int(page.size.height)) { page.draw(in: $0) }
    // White just inside the frame, under the words, where the green picture would be.
    #expect(pixels[Int(mark.frame.minX) + 1, Int(mark.frame.minY) + 1] == [255, 255, 255])
    #expect(pixels[Int(mark.frame.minX) + 1, Int(mark.frame.minY) - 3] != [255, 255, 255])
  }
}

extension Mark {
  fileprivate var stamp: Stamp? { if case .stamp(let stamp) = kind { stamp } else { nil } }
  fileprivate var note: TextNote? { if case .text(let note) = kind { note } else { nil } }
}
