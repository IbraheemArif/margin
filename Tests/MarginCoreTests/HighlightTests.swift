import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Words marked line by line, and several marks changed at once.
struct HighlightTests {
  let folder: TemporaryFolder
  var packet: Packet
  static let lines = [
    CGRect(x: 100, y: 700, width: 200, height: 14), CGRect(x: 72, y: 685, width: 260, height: 14),
    CGRect(x: 72, y: 670, width: 80, height: 14),
  ]

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["ONE", "TWO"]).data))
  }

  private func marked() throws -> (Packet, Mark.ID) {
    var packet = packet
    let mark = Mark(.highlight(Highlight(Self.lines)))
    try packet.add(mark, to: packet.firstPage)
    return (packet, mark.id)
  }

  private func areas(_ packet: Packet, _ id: Mark.ID) -> [CGRect] {
    guard case .highlight(let words) = packet.page(with: id)?[id]?.kind else { return [] }
    return words.areas
  }

  @Test func isFoundOnItsLinesAndNotBetweenThem() throws {
    let (packet, id) = try marked()
    let page = packet.pages[0]
    #expect(packet.undoName == "Highlight" && page[id]?.ink == .yellow)
    #expect(page[id]?.frame == CGRect(x: 72, y: 670, width: 260, height: 44))
    #expect(page.mark(at: CGPoint(x: 80, y: 690))?.id == id)
    #expect(page.mark(at: CGPoint(x: 80, y: 710), within: 3) == nil, "before the first line")
    #expect(page.mark(at: CGPoint(x: 250, y: 675), within: 3) == nil, "after the last one")
  }

  @Test func isMovedRecolouredAndTakenBackLikeAnyMark() throws {
    var (packet, id) = try marked()
    try packet.move(mark: id, by: CGSize(width: 10, height: -20))
    #expect(areas(packet, id) == Self.lines.map { $0.offsetBy(dx: 10, dy: -20) })
    try packet.restyle(mark: id, ink: .blue)
    #expect(packet.pages[0][id]?.ink == .blue)
    packet.undo()
    packet.undo()
    #expect(areas(packet, id) == Self.lines)
  }

  @Test func isStretchedAtItsEnds() throws {
    var (packet, id) = try marked()
    let mark = try #require(packet.pages[0][id])
    #expect(mark.handles == [.start: CGPoint(x: 100, y: 714), .end: CGPoint(x: 152, y: 670)])
    try packet.resize(mark: id, .start, to: CGPoint(x: 80, y: 900))
    try packet.resize(mark: id, .end, to: CGPoint(x: 200, y: 0))
    #expect(areas(packet, id)[0] == CGRect(x: 80, y: 700, width: 220, height: 14))
    #expect(areas(packet, id)[1] == Self.lines[1])
    #expect(areas(packet, id)[2] == CGRect(x: 72, y: 670, width: 128, height: 14))
    // Never past the other side.
    try packet.resize(mark: id, .end, to: CGPoint(x: 0, y: 0))
    #expect(areas(packet, id)[2].width == 2)
  }

  @Test func turnsWithThePage() throws {
    var (packet, id) = try marked()
    packet.turn([packet.firstPage])
    // What was at the left is at the top now, and the first line is the one at the right.
    let turned = areas(packet, id)
    #expect(turned[0] == CGRect(x: 700, y: 612 - 300, width: 14, height: 200))
    let handles = try #require(packet.pages[0][id]).handles
    #expect(handles == [.start: CGPoint(x: 714, y: 512), .end: CGPoint(x: 670, y: 460)])
    try packet.resize(mark: id, .end, to: CGPoint(x: 0, y: 400))
    #expect(areas(packet, id)[2] == CGRect(x: 670, y: 400, width: 14, height: 140))
    for _ in 0..<3 { packet.turn([packet.firstPage]) }
    #expect(areas(packet, id)[0] == Self.lines[0])
  }

  @Test func isDrawnAsHighAsTheLineAndNotTwice() throws {
    var packet = packet
    let overlapping = [
      CGRect(x: 100, y: 300, width: 200, height: 20),
      CGRect(x: 100, y: 290, width: 200, height: 20),
    ]
    try packet.add(Mark(.highlight(Highlight(overlapping))), to: packet.firstPage)
    let page = packet.pages[0]
    let pixels = try Pixels(width: 612, height: 792) { page.draw(in: $0) }
    #expect(pixels[150, 295] == pixels[150, 305], "where they lie on each other as well")
    #expect(pixels[150, 305] != pixels[150, 325] && pixels[150, 315] != pixels[150, 325])
    #expect(pixels[150, 288] == pixels[150, 325] && pixels[99, 305] == pixels[150, 325])
  }

  @Test func comesBackWithTheWork() throws {
    var (packet, id) = try marked()
    packet.turn([packet.firstPage])
    let work = try SavedWork(reading: packet.savedWork.data())
    let restored = try Packet(restoring: work, files: packet.sources)
    #expect(restored.pages[0].marks == packet.pages[0].marks && restored.pages[0][id] != nil)
  }

  @Test(arguments: [
    [], [CGRect(x: 10, y: 10, width: 0, height: 5)],
    [CGRect(x: 10, y: CGFloat.nan, width: 9, height: 5)],
    [CGRect(x: 9_000, y: 10, width: 9, height: 5)],
    Array(repeating: CGRect(x: 10, y: 10, width: 9, height: 5), count: 2_001),
  ]) func refusesAreasThatCannotBe(_ areas: [CGRect]) {
    #expect(!Mark(.highlight(Highlight(areas))).isUsable(on: CGSize(width: 612, height: 792)))
  }

  // MARK: Several at once

  @Test func severalMarksMoveInOneStep() throws {
    var (packet, id) = try marked()
    let box = Mark.box(CGRect(x: 50, y: 50, width: 40, height: 40))
    let other = Mark.box(CGRect(x: 50, y: 50, width: 40, height: 40))
    try packet.add(box, to: packet.firstPage)
    try packet.add(other, to: packet.pages[1].id)
    let gesture = Packet.Gesture()
    for step in 1...5 {
      try packet.move(
        marks: [id, box.id, other.id], by: CGSize(width: CGFloat(step) * 4, height: 0),
        during: gesture)
    }
    #expect(packet.undoName == "Move Marks")
    #expect(areas(packet, id)[0].minX == 120 && packet.pages[1][other.id]?.frame.minX == 70)
    packet.undo()
    #expect(areas(packet, id) == Self.lines && packet.pages[0][box.id] == box)
    #expect(packet.pages[1][other.id] == other && packet.undoName == "Draw Box")
  }

  @Test func filesThatArriveTogetherAreOneStep() throws {
    var packet = packet
    let more = try folder.open(RawPDF.pages(["A", "B"]).data, as: "more.pdf")
    let gesture = Packet.Gesture()
    let before = packet.pages.map(\.id)
    try packet.insert(more, at: 1, during: gesture)
    try packet.insert(PagePicture(PagesTests.picture(40, 30)), at: 3, during: gesture)
    #expect(packet.pages.count == 5 && packet.pages[3].picture != nil)
    packet.undo()
    #expect(packet.pages.map(\.id) == before && !packet.canUndo)
    packet.redo()
    #expect(packet.pages.count == 5 && packet.pages[4].id == before[1])
  }
}
