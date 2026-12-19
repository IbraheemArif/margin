import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Work on one version of a PDF that is taken to another one.
struct FittedWorkTests {
  let folder: TemporaryFolder
  let old: SourceFile
  let added: SourceFile
  var packet: Packet

  init() throws {
    folder = try TemporaryFolder()
    old = try folder.open(RawPDF.pages(["A", "B", "C"]).data, as: "old.pdf")
    added = try folder.open(RawPDF.pages(["X"]).data, as: "added.pdf")
    packet = Packet(old)
  }

  private static let box = Mark.box(CGRect(x: 100, y: 200, width: 80, height: 40))

  private func fitted(to pages: [String]) throws -> (packet: Packet, left: Int) {
    let new = try folder.open(RawPDF.pages(pages).data, as: "new.pdf")
    let (work, left) = try packet.savedWork.fitted(to: Packet(new), insteadOf: old.digest)
    return (try Packet(restoring: work, files: [new, added]), left)
  }

  /// What is on each page that is sent, by its number in the new file, with -1 for the added one.
  private func numbers(_ packet: Packet) -> [Int] {
    packet.pages.map { $0.source.map { $0.file.digest == added.digest ? -1 : $0.index } ?? -2 }
  }

  @Test mutating func keepsEverythingInItsPlace() throws {
    let ids = packet.pages.map(\.id)
    try packet.add(Self.box, to: ids[1])
    packet.turn([ids[1]])
    try packet.append(added)
    packet.move(ids[2], to: 0)
    try packet.takeOut(ids[0])
    let (new, left) = try fitted(to: ["A2", "B2", "C2"])
    #expect(left == 0 && numbers(new) == [2, 1, -1])
    #expect(new.heldBack.map(\.id) == [ids[0]])
    #expect(new.pages[1].marks == packet.pages[1].marks && new.pages[1].turn == QuarterTurn(1))
    #expect(new.pages[1].id == ids[1], "what is said about its blanks goes by that")
    #expect(try text(of: Export.data(for: [new.pages[0]])) == "C2")
  }

  /// A page the person has never seen must not be missing from the copy without a word.
  @Test mutating func showsPagesThatAreNew() throws {
    try packet.append(added)
    packet.move(packet.pages[0].id, to: 2)
    #expect(numbers(packet) == [1, 2, 0, -1])
    let (new, left) = try fitted(to: ["A", "B", "C", "D", "E"])
    #expect(left == 0 && numbers(new) == [1, 2, 3, 4, 0, -1])
  }

  @Test mutating func countsWhatHasNoPlaceAnyMore() throws {
    try packet.add(Self.box, to: packet.pages[2].id)
    try packet.add(
      .blackout(CGRect(x: 10, y: 10, width: 50, height: 10), text: "B"), to: packet.pages[1].id)
    let (new, left) = try fitted(to: ["A", "B"])
    #expect(left == 1 && numbers(new) == [0, 1] && new.pages[1].blackoutCount == 1)
  }

  @Test mutating func leavesOutMarksThatAreOffASmallerPage() throws {
    try packet.add(Self.box, to: packet.firstPage)
    try packet.add(
      .box(CGRect(x: 10, y: 10, width: 20, height: 20)), to: packet.firstPage)
    var small = RawPDF.pages(["A", "B", "C"])
    small.objects[1] = small.objects[1].replacing("612 792", with: "90 90")
    let new = Packet(try folder.open(small.data, as: "small.pdf"))
    let (work, left) = try packet.savedWork.fitted(to: new, insteadOf: old.digest)
    #expect(left == 1)
    #expect(try Packet(restoring: work, files: new.sources).pages[0].marks.count == 1)
  }

  /// Sending what someone held back would be worse than not bringing anything.
  @Test mutating func neverSendsWhatWasHeldBack() throws {
    let ids = packet.pages.map(\.id)
    try packet.takeOut([ids[0]])
    #expect(throws: Problem.workDoesNotFit) { try fitted(to: ["A"]) }
  }

  @Test func takesAPhotoToItsNewVersion() throws {
    let picture = try PagePicture(PagesTests.picture(60, 80))
    var packet = try Packet([picture])
    try packet.add(Self.box, to: packet.firstPage)
    let new = try Packet([PagePicture(PagesTests.picture(80, 60))])
    let (work, left) = try packet.savedWork.fitted(to: new, insteadOf: picture.digest)
    #expect(left == 0 && work.pictures == Set(new.pictures.map(\.digest)))
  }
}
