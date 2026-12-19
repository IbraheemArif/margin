import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

struct PacketTests {
  let folder: TemporaryFolder
  var packet: Packet

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["ONE", "TWO", "THREE"]).data))
  }

  private func order(_ packet: Packet) throws -> [String] {
    try text(of: Export.data(for: packet.pages))
      .split(separator: "\n").map(String.init)
  }

  @Test mutating func movesPages() throws {
    packet.move(packet.pages[0].id, to: 2)
    #expect(try order(packet) == ["TWO", "THREE", "ONE"])
    packet.move(packet.pages[2].id, to: 0)
    #expect(try order(packet) == ["ONE", "TWO", "THREE"])
  }

  @Test mutating func ignoresAMoveOffTheEnd() {
    let before = packet.pages.map(\.id)
    packet.move(before[0], to: -1)
    packet.move(before[0], to: 3)
    #expect(packet.pages.map(\.id) == before)
    #expect(!packet.canUndo)
  }

  @Test mutating func keepsTheLastPage() throws {
    try packet.takeOut(packet.pages[0].id)
    try packet.takeOut(packet.pages[0].id)
    let last = packet.pages[0].id
    #expect(throws: Problem.lastPage) { try packet.takeOut(last) }
    #expect(packet.pages.map(\.id) == [last])
  }

  @Test mutating func undoesEveryKindOfChangeInTurn() throws {
    let before = packet.pages.map(\.id)
    let other = try folder.open(RawPDF.pages(["FOUR"]).data, as: "other.pdf")

    try packet.add(.blackout(CGRect(x: 10, y: 10, width: 50, height: 50)), to: before[1])
    packet.move(before[1], to: 0)
    try packet.takeOut(before[2])
    try packet.append(other)
    #expect(packet.pages.count == 3 && packet.pages[0].hasBlackout)

    let new = packet.pages[2].id
    #expect(packet.undo()?.page == new)
    #expect(packet.pages.map(\.id) == [before[1], before[0]])
    #expect(packet.undo()?.page == before[2])
    #expect(packet.undo()?.page == before[1])
    #expect(packet.pages.map(\.id) == before && packet.pages[1].hasBlackout)
    #expect(packet.undo()?.page == before[1])
    #expect(!packet.pages.contains(where: \.hasBlackout) && !packet.canUndo)
    #expect(packet.undo() == nil && packet.pages.map(\.id) == before)
  }

  @Test mutating func addsTheSameFileTwiceAsSeparatePages() throws {
    let other = try folder.open(RawPDF.pages(["FOUR"]).data, as: "other.pdf")
    try packet.append(other)
    try packet.append(other)
    try packet.add(.pen([.zero, CGPoint(x: 9, y: 9)]), to: packet.pages[3].id)
    #expect(Set(packet.pages.map(\.id)).count == 5)
    #expect(packet.pages.map(\.marks.count) == [0, 0, 0, 1, 0])
  }

  @Test mutating func refusesToGrowPastThePageLimit() throws {
    let many = RawPDF.pages(Array(repeating: "X", count: Limits.pages - 2)).data
    #expect(throws: Problem.tooManyPages) {
      try packet.append(folder.open(many, as: "many.pdf"))
    }
    #expect(packet.pages.count == 3 && packet.sources.count == 1)
  }

  @Test(arguments: [
    Mark.blackout(.zero), .blackout(.null),
    .blackout(CGRect(x: CGFloat.nan, y: 0, width: 5, height: 5)),
    .blackout(CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 5)),
    .blackout(CGRect(x: 700, y: 0, width: 5, height: 5)),
    .pen([]), .pen([.zero]), Mark(.pen(Stroke([.zero, CGPoint(x: CGFloat.nan, y: 0)]))),
    .arrow(from: .zero, to: .zero), .box(CGRect(x: 9, y: 9, width: 0, height: 5)),
    Mark(.text(TextNote("", topLeft: CGPoint(x: 5, y: 50), width: 50))),
    Mark(.pen(Stroke([.zero, CGPoint(x: 9, y: 9)])), width: .nan),
  ])
  mutating func saysSoWhenAMarkCannotBeKept(_ mark: Mark) {
    let page = packet.pages[0].id
    #expect(throws: Problem.unusableMark) { try packet.add(mark, to: page) }
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo)
  }

  @Test mutating func saysSoWhenThePageIsGone() throws {
    let page = packet.pages[0].id
    try packet.takeOut(page)
    #expect(throws: Problem.unusableMark) {
      try packet.add(.blackout(CGRect(x: 1, y: 1, width: 9, height: 9)), to: page)
    }
  }

  @Test func keepsANoteReadableAtTheEdgeOfThePage() throws {
    let box = Mark.text(
      String(repeating: "word ", count: 80), at: CGPoint(x: 610, y: 500), on: packet.pages[0]
    ).frame
    #expect(box.maxX <= 612 && box.width >= 100 && box.maxY == 500 && box.height > 100)
  }
}
