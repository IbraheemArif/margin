import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

@Suite struct DeletedPageTests {
  private func packet(_ count: Int = 4) throws -> Packet {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 300, height: 400)
    let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
    for _ in 0..<count {
      context.beginPDFPage(nil)
      context.endPDFPage()
    }
    context.closePDF()
    return Packet(try SourceFile(contents: data as Data, from: URL(filePath: "/nowhere/Four.pdf")))
  }

  @Test("A deleted page is in no copy and not in the margin, and undo brings it back where it was")
  func undo() throws {
    var packet = try packet()
    let ids = packet.pages.map(\.id)
    try packet.takeOut(ids[2])
    try packet.delete(pages: [ids[1], ids[2]])
    #expect(packet.pages.map(\.id) == [ids[0], ids[3]] && packet.heldBack.isEmpty)
    packet.putBack(ids[2])
    #expect(packet.pages.count == 2, "it is gone and not held back")
    packet.undo()
    #expect(packet.pages.map(\.id) == [ids[0], ids[1], ids[3]] && packet.heldBack.map(\.id) == [ids[2]])
    packet.redo()
    #expect(packet.pages.count == 2 && packet.heldBack.isEmpty)
    #expect(throws: Problem.lastPage) { try packet.delete(pages: packet.pages.map(\.id)) }
  }

  @Test("It stays deleted when the work is opened again, and a version that doesn't know it holds it back")
  func kept() throws {
    var packet = try packet()
    let ids = packet.pages.map(\.id)
    try packet.delete(pages: [ids[1]])
    let data = try packet.savedWork.data()
    let again = try Packet(restoring: SavedWork(reading: data), files: packet.sources)
    #expect(again.pages.map(\.id) == [ids[0], ids[2], ids[3]] && again.heldBack.isEmpty)
    let old = try #require(String(data: data, encoding: .utf8)).replacing("\"isGone\":true,", with: "")
    let before = try Packet(restoring: SavedWork(reading: Data(old.utf8)), files: packet.sources)
    #expect(before.pages.count == 3 && before.heldBack.map(\.id) == [ids[1]])
  }

  @Test("On another version of the PDF it doesn't come back by itself")
  func fitted() throws {
    var packet = try packet()
    try packet.delete(pages: [packet.pages[1].id])
    let other = try self.packet(5)
    let old = try #require(packet.sources.first?.digest)
    let fitted = try packet.savedWork.fitted(to: other, insteadOf: old)
    let work = try Packet(restoring: fitted.work, files: other.sources)
    // Nothing says which page is which, so it is held back and named, and never sent in silence.
    #expect(work.pages.count + work.heldBack.count == 5)
    #expect(work.pages.count == 4 && fitted.doubtfulHeld.count == 1)
  }

  @Test("A blank page is as large as the one before it, and is part of the copy")
  func blank() throws {
    var packet = try packet(1)
    try packet.insert(.blank(packet.pages[0].size), at: 1)
    #expect(packet.pages.count == 2 && packet.pages[1].size == packet.pages[0].size)
    packet.undo()
    #expect(packet.pages.count == 1)
    #expect(throws: (any Error).self) { try SourceFile.blank(CGSize(width: 0, height: 10)) }
  }
}
