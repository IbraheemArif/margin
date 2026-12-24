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
    let fitted = try packet.savedWork.fitted(to: Packet(new), insteadOf: old.digest)
    return (try Packet(restoring: fitted.work, files: [new, added]), fitted.left)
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

  /// The new version may say something else in the same place, and so may a page that was laid straight.
  @Test mutating func forgetsWhatWasUnderTheBlack() throws {
    let id = packet.pages[0].id
    let area = CGRect(x: 60, y: 60, width: 200, height: 40)
    try packet.add(.blackout(area, text: "5550104728"), to: id)
    let new = try fitted(to: ["A2", "B2", "C2"]).packet
    let black = try #require(new.pages[0].marks.first?.blackout)
    #expect(black.area == area && black.text == nil)
    #expect(Hidden(in: new).pagesToRead.map(\.id) == [id])
    // Cropping and turning leave it over the same words.
    packet.turn([id])
    try packet.crop([id: CGRect(x: 0, y: 0, width: 300, height: 600)])
    #expect(packet.pages[0].marks.first?.blackout?.text == "5550104728")
    // Moved, it lies on others.
    try packet.move(mark: try #require(packet.pages[0].marks.first).id, by: CGSize(width: 9, height: 0))
    #expect(packet.pages[0].marks.first?.blackout?.text == nil)
  }

  /// Taking work of 0.9.1 to a new version, or leaving out a lost file, doesn't make its reading any better.
  @Test(arguments: [true, false]) func readsAnewWhatAnOlderVersionHasRead(isOld: Bool) throws {
    var packet = packet
    try packet.append(added)
    let area = CGRect(x: 60, y: 60, width: 200, height: 40)
    try packet.add(.blackout(area, text: "5550104728"), to: packet.pages[3].id)
    var kept = try #require(JSONSerialization.jsonObject(with: packet.savedWork.data()) as? [String: Any])
    if isOld { kept["reader"] = nil }
    let work = try SavedWork(reading: JSONSerialization.data(withJSONObject: kept))
    let new = try folder.open(RawPDF.pages(["A2", "B2", "C2"]).data, as: "new.pdf")
    let fitted = try work.fitted(to: Packet(new), insteadOf: old.digest).work
    for work in [fitted, try fitted.without([new.digest]).work] {
      let back = try Packet(restoring: work, files: [new, added])
      #expect(back.pages.last?.marks.first?.blackout?.text == (isOld ? nil : "5550104728"))
    }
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
    let fitted = try packet.savedWork.fitted(to: new, insteadOf: old.digest)
    #expect(fitted.left == 1)
    #expect(try Packet(restoring: fitted.work, files: new.sources).pages[0].marks.count == 1)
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
    let fitted = try packet.savedWork.fitted(to: new, insteadOf: picture.digest)
    #expect(fitted.left == 0 && fitted.work.pictures == Set(new.pictures.map(\.digest)))
  }

  // MARK: Pages that are known again

  private func recognised(_ pages: [String]) throws -> (packet: Packet, fitted: FittedWork) {
    let new = try folder.open(RawPDF.pages(pages).data, as: "new.pdf")
    let fitted = try packet.savedWork.fitted(
      to: Packet(new), insteadOf: old.digest,
      known: (Packet(old).pages.map(PageLikeness.init), Packet(new).pages.map(PageLikeness.init)))
    return (try Packet(restoring: fitted.work, files: [new, added]), fitted)
  }

  private static let black = Mark.blackout(CGRect(x: 10, y: 10, width: 50, height: 10), text: "B")

  @Test mutating func holdsBackTheSamePageAfterOneWasPutInFront() throws {
    let ids = packet.pages.map(\.id)
    try packet.takeOut(ids[1])
    try packet.add(Self.black, to: ids[2])
    let (new, fitted) = try recognised(["Cover", "A", "B", "C"])
    #expect(numbers(new) == [0, 1, 3] && new.heldBack.first?.id == ids[1])
    #expect(new.pages[2].blackoutCount == 1 && new.pages[2].id == ids[2])
    #expect(fitted.left == 0 && fitted.doubtfulHeld.isEmpty && fitted.doubtfulBlack.isEmpty)
    #expect(try text(of: Export.data(for: new.pages.prefix(2).map { $0 })) == "Cover\nA")
  }

  @Test mutating func followsPagesThatWereMoved() throws {
    let ids = packet.pages.map(\.id)
    try packet.takeOut(ids[0])
    try packet.add(Self.box, to: ids[1])
    let (new, fitted) = try recognised(["B", "C", "A"])
    #expect(numbers(new) == [0, 1] && new.heldBack.map(\.id) == [ids[0]])
    #expect(new.pages[0].marks == [Self.box] && fitted.doubtfulHeld.isEmpty)
  }

  /// The page that is held back was changed as well, so nobody can say which one it is now.
  @Test mutating func saysWhichPagesItCannotKnowAgain() throws {
    let ids = packet.pages.map(\.id)
    try packet.takeOut(ids[1])
    try packet.add(Self.black, to: ids[0])
    let (new, fitted) = try recognised(["Cover", "A, changed", "B, changed", "C"])
    #expect(fitted.doubtfulHeld == [1] && fitted.doubtfulBlack == [ids[0]])
    #expect(numbers(new) == [0, 2, 3])

    // Known by nobody, it goes by the numbers, and all of it is in doubt.
    let other = try folder.open(RawPDF.pages(["A", "B", "C"]).data, as: "unknown.pdf")
    let unknown = try packet.savedWork.fitted(to: Packet(other), insteadOf: old.digest)
    #expect(unknown.doubtfulHeld == [1] && unknown.doubtfulBlack == [ids[0]])
  }

  /// Every other page is known, so this one that nobody knows is most likely the one that was held back, wherever it is.
  @Test mutating func neverTakesAPageThatWasHeldBackForANewOne() throws {
    let ids = packet.pages.map(\.id)
    try packet.takeOut(ids[1])
    let (new, fitted) = try recognised(["A", "C", "B, changed"])
    #expect(numbers(new) == [0, 1] && fitted.doubtfulHeld == [2] && fitted.left == 0)
  }

  @Test mutating func leavesOutAPageThatIsGoneAndNoOther() throws {
    let ids = packet.pages.map(\.id)
    try packet.add(Self.box, to: ids[2])
    try packet.add(Self.black, to: ids[1])
    let (new, fitted) = try recognised(["A", "C"])
    #expect(fitted.left == 1 && new.pages.map(\.id) == [ids[0], ids[2]] && new.pages[1].marks == [Self.box])
    #expect(fitted.doubtfulBlack.isEmpty, "its page is gone")
  }

  @Test func knowsAPageByItsWordsOrByHowItLooks() throws {
    func likeness(_ pages: [String]) throws -> [PageLikeness?] {
      try folder.open(RawPDF.pages(pages).data, as: "some.pdf").pages.map(PageLikeness.init)
    }
    let pages = try likeness(["The same", "Thesame", "Another", ""])
    #expect(pages.prefix(3).allSatisfy { $0 != nil } && pages[3] == nil, "an empty page looks like any other")
    #expect(pages[0] == pages[1], "where a word ends isn't the same in every version of macOS")
    #expect(Set(pages).count == 3)
    #expect(try likeness(["Another"]) == [pages[2]], "in any file")
    let pictures = try [PagesTests.picture(60, 80), PagesTests.picture(60, 80)].map(PagePicture.init)
    let photos = try Packet(pictures).pages.map(PageLikeness.init)
    #expect(photos[0] != nil && photos[0] == photos[1])
    var turned = try Packet([pictures[0]])
    turned.turn([turned.firstPage])
    #expect(PageLikeness(turned.pages[0]) == photos[0], "as it was opened")
    let kept = try JSONEncoder().encode(photos)
    #expect(try JSONDecoder().decode([PageLikeness?].self, from: kept) == photos)
    #expect(throws: Problem.savedWorkDamaged) {
      try JSONDecoder().decode([PageLikeness?].self, from: Data(#"["AAEC"]"#.utf8))
    }
  }

  // MARK: Files that are lost

  @Test mutating func leavesOutOnlyThePagesOfAFileThatIsLost() throws {
    try packet.append(added)
    let picture = try PagePicture(PagesTests.picture(60, 80))
    try packet.insert(picture, at: 0)
    let ids = packet.pages.map(\.id)
    for id in ids { try packet.add(.box(CGRect(x: 20, y: 20, width: 30, height: 30)), to: id) }
    let (work, left) = try packet.savedWork.without([added.digest])
    let without = try Packet(restoring: work, files: [old], pictures: [picture.digest: picture.data])
    #expect(left == 1 && without.pages.map(\.id) == Array(ids.prefix(4)))
    #expect(without.pages.allSatisfy { $0.marks.count == 1 })
    let (rest, more) = try packet.savedWork.without([added.digest, picture.digest])
    #expect(more == 2 && rest.sources.map(\.digest) == [old.digest])

    // What is left has to be something that can be sent.
    try packet.takeOut(Array(ids.dropFirst().prefix(3)))
    #expect(throws: Problem.workDoesNotFit) { try packet.savedWork.without([added.digest, picture.digest]) }
  }
}
