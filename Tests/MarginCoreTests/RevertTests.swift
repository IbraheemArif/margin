import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Going back to the original: a copy is then exactly the file's pages, and Undo brings back every bit of the work.
struct RevertTests {
  let folder: TemporaryFolder
  let original: Packet
  var packet: Packet
  /// Over the line of text on each page that `RawPDF.pages` makes.
  static let line = CGRect(x: 60, y: 690, width: 200, height: 30)
  static let words = ["FIRST", "SECOND", "THIRD"]
  /// What the work writes, which no copy of the original may have.
  static let work = ["ANSWERWORD", "NOTEWORD", "OTHERFILE"]

  init() throws {
    folder = try TemporaryFolder()
    original = Packet(try folder.open(RawPDF.pages(Self.words).data))
    packet = original
  }

  /// A bit of everything: an answer, a note, a black area, a turn, a crop, a page from another file, a blank page, one
  /// left out, one deleted and another order.
  private mutating func work() throws {
    let (first, second, third) = (packet.pages[0].id, packet.pages[1].id, packet.pages[2].id)
    let area = CGRect(x: 60, y: 600, width: 300, height: 20)
    let place = Answer.Place.letters([.init(Self.work[0], at: CGPoint(x: 62, y: 604))], size: 12, angle: 0)
    try packet.add(Mark(.answer(Answer(Self.work[0], place: place, area: area))), to: first)
    try packet.add(Mark.text(Self.work[1], at: CGPoint(x: 80, y: 400), on: packet.pages[0]), to: first)
    try packet.add(.blackout(Self.line), to: second)
    packet.turn([third])
    try packet.crop([second: CGRect(x: 0, y: 300, width: 612, height: 492)])
    try packet.append(folder.open(RawPDF.pages([Self.work[2], "MORE"]).data, as: "Invoice.pdf"))
    try packet.insert(.blank(CGSize(width: 612, height: 792)), at: 1)
    try packet.takeOut(packet.pages[packet.pages.count - 1].id)
    try packet.delete(pages: [third])
    packet.move(first, to: 2)
  }

  /// The pages of a copy: how many, their sizes, and the words on each.
  private func pages(of copy: Data) throws -> [String] {
    let document = try #require(PDFDocument(data: copy))
    return (0..<document.pageCount).map { index in
      let page = document.page(at: index)
      let size = page?.bounds(for: .mediaBox).size ?? .zero
      return "\(size.width)x\(size.height) \(page?.string ?? "")"
    }
  }

  @Test mutating func aCopyAfterRevertingIsTheOriginal() throws {
    try work()
    let departures = packet.departures(from: original)
    #expect(departures.made.answers == 1 && departures.made.blackouts == 1 && departures.made.others == 1)
    #expect(departures.made.heldPages == 1 && departures.isRearranged)
    #expect(departures.added.map(\.name) == [nil, "Invoice.pdf"] && departures.added.map(\.count) == [1, 2])
    #expect(!packet.isLike(original))

    packet.revert(to: original)
    #expect(packet.isLike(original) && packet.heldBack.isEmpty && packet.departures(from: original).isEmpty)
    #expect(packet.undoName == "Revert to Original")
    let copy = try Export.data(for: packet.pages)
    #expect(try pages(of: copy) == pages(of: Export.data(for: original.pages)))
    #expect(try survivors(Self.work + ["MORE"], in: copy) == [])
    #expect(try survivors(Self.words, in: copy) == Self.words)
    #expect(!Export.isPicturesOnly(packet.pages))
  }

  @Test mutating func undoBringsBackEveryBit() throws {
    try work()
    let before = packet.savedWork
    let held = packet.heldBack.map(\.id)
    let blackedOut = try Export.data(for: packet.pages)
    packet.revert(to: original)
    let reverted = packet.savedWork
    #expect(packet.canUndo && packet.undoName == "Revert to Original")

    packet.undo()
    #expect(packet.savedWork == before && packet.heldBack.map(\.id) == held)
    let copy = try Export.data(for: packet.pages)
    // What was blacked out is covered again, and nothing of it can be read.
    #expect(Export.isPicturesOnly(packet.pages))
    #expect(try survivors(["SECOND"], in: copy) == [])
    #expect(try pages(of: copy).count == pages(of: blackedOut).count)

    packet.redo()
    #expect(packet.isLike(original) && packet.savedWork.pages.count == reverted.pages.count)
    packet.undo()
    // And the work before it is undone step by step, as before.
    packet.undo()
    #expect(packet.savedWork != before && packet.canUndo)
  }

  @Test mutating func pageNumbersAndTheWatermarkGoAndComeBack() throws {
    let labels = PageLabels(numbers: PageNumbers(words: "Page {n}"), watermark: Watermark(words: "DRAFT"))
    packet.setLabels(labels, named: "Add Page Numbers")
    #expect(!packet.isLike(original) && packet.departures(from: original).labels == labels)
    #expect(packet.pages.allSatisfy { $0.number != nil && $0.watermark != nil })

    packet.revert(to: original)
    #expect(packet.isLike(original) && packet.labels.isEmpty && packet.departures(from: original).isEmpty)
    #expect(packet.pages.allSatisfy { $0.number == nil && $0.watermark == nil })
    packet.undo()
    #expect(packet.labels == labels && packet.pages.allSatisfy { $0.number != nil && $0.watermark != nil })
  }

  @Test mutating func whatWasKeptComesBackFromTheSavedWorkAlone() throws {
    try work()
    let other = try #require(packet.sources.first { $0.url.lastPathComponent == "Invoice.pdf" })
    let blank = try #require(packet.sources.first { $0.isBlank })
    packet.revert(to: original)
    // A later sitting has the saved work and the files, and no undo.
    let back = try Packet(restoring: packet.savedWork, files: packet.sources)
    #expect(back.isLike(original) && !back.canUndo)
    #expect(Set(packet.sources.map(\.digest)).isSuperset(of: [other.digest, blank.digest]))
  }

  @Test mutating func aDocumentJoinedFromFilesGoesBackToWhatWasJoined() throws {
    let joining = try folder.open(RawPDF.pages(["JOINED", "TOO"]).data, as: "Invoice.pdf")
    try packet.append(joining)
    let begun = original.joined(with: Array(packet.pages[3...]))
    #expect(begun.pages.count == 5 && packet.isLike(begun) && !begun.canUndo)
    #expect(packet.departures(from: begun).isEmpty)
    #expect(packet.departures(from: original).added.map(\.name) == ["Invoice.pdf"])

    try packet.add(.blackout(Self.line), to: packet.pages[4].id)
    packet.turn([packet.pages[0].id])
    packet.revert(to: begun)
    #expect(packet.isLike(begun))
    let copy = try Export.data(for: packet.pages)
    #expect(try survivors(Self.words + ["JOINED", "TOO"], in: copy) == Self.words + ["JOINED", "TOO"])

    // Kept as saved work, it can be brought back with the same files.
    let back = try Packet(restoring: begun.savedWork, files: packet.sources)
    #expect(packet.isLike(back))
  }
}
