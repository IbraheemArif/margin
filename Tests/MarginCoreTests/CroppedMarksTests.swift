import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Marks on what was cut off a page. They are out of sight with it, and have to be there again when it comes back: above
/// all the black ones, or what they cover would go out uncovered.
struct CroppedMarksTests {
  let folder: TemporaryFolder
  let file: SourceFile
  var packet: Packet
  static let number = "5550104728"
  /// Over the only line of page 1.
  static let black = Mark.blackout(CGRect(x: 66, y: 690, width: 340, height: 30), text: "Passport \(number)")
  /// Without that line.
  static let kept = CGRect(x: 50, y: 100, width: 400, height: 500)

  init() throws {
    folder = try TemporaryFolder()
    file = try folder.open(RawPDF.pages(["Passport \(Self.number)", "Nobody at all", "It was \(Self.number)"]).data)
    packet = Packet(file)
  }

  private func reopened(_ packet: Packet) throws -> Packet {
    try Packet(
      restoring: SavedWork(reading: packet.savedWork.data()), files: packet.sources,
      pictures: Dictionary(uniqueKeysWithValues: packet.pictures.map { ($0.digest, $0.data) }))
  }

  private func saysNothing(_ page: Page) throws {
    let copy = try Export.data(for: [page])
    #expect(try survivors([Self.number, "Passport"], in: copy).isEmpty)
    #expect(try text(of: copy).isEmpty)
    // The pixels as well: a page with nothing but that line has no other ink, and black where it was.
    let cover = try #require(page.marks.first)
    func darkness(_ draw: (CGContext) -> Void) throws -> [Double] {
      let seen = Rendering(size: page.size, scale: 1, drawing: draw)
      return try #require(seen).darkness(side: 6)
    }
    let here = try darkness { page.draw(in: $0) }
    let wanted = try darkness { cover.draw(in: $0) }
    #expect(here == wanted, "something else than the cover can be seen")
  }

  enum Detour: CaseIterable { case none, turned, croppedAgain, reopened, undone, straightened }

  @Test(
    "What was covered before the crop is covered when the whole page is shown", arguments: Detour.allCases,
    [false, true])
  func comesBackCovered(_ detour: Detour, isWhite: Bool) throws {
    var packet = packet
    let id = packet.firstPage
    let cover = isWhite ? Mark.whiteOut(Self.black.frame, paper: .white) : Self.black
    try packet.add(cover, to: id)
    try packet.crop([id: Self.kept])
    #expect(packet.pages[0].marks.isEmpty && packet.pages[0].cutOff.map(\.id) == [cover.id])
    switch detour {
    case .none: break
    case .turned:
      packet.turn([id])
      packet.turn([id], by: QuarterTurn(2))
    case .croppedAgain: try packet.crop([id: CGRect(x: 20, y: 30, width: 200, height: 100)])
    case .reopened: packet = try reopened(packet)
    case .undone:
      packet.undo()
      packet.redo()
      packet.turn([id])
      packet.undo()
    case .straightened:
      let lean = CGAffineTransform(rotationAngle: 0.04)
      let picture = try PagePicture(PagesTests.picture(400, 500))
      try packet.replace(id, with: picture, size: Self.kept.size) { $0.applying(lean) }
      #expect(packet.pages[0].marks.isEmpty && packet.pages[0].cutOff.count == 1 && !packet.pages[0].isTrimmed)
      packet = try reopened(packet)
      #expect(packet.pages[0].marks.isEmpty && packet.pages[0].cutOff.count == 1)
      try packet.restoreOriginal(of: id) { $0.applying(lean.inverted()) }
    }
    #expect(packet.pages[0].marks.isEmpty && packet.pages[0].cutOff.count == 1)
    packet.uncrop([id])
    let page = packet.pages[0]
    let back = try #require(page.marks.first)
    #expect(page.cutOff.isEmpty && page.marks.map(\.id) == [cover.id])
    #expect(back.isWhiteOut == isWhite)
    if detour != .turned, detour != .straightened {
      #expect(abs(back.frame.minX - cover.frame.minX) < 1e-6)
      #expect(abs(back.frame.maxY - cover.frame.maxY) < 1e-6)
    }
    try saysNothing(page)
    // It is as good as any other that was never cut off.
    if !isWhite { #expect(packet.heldBack.map(\.id) == [cover.id]) }
    try saysNothing(try reopened(packet).pages[0])
  }

  @Test mutating func nobodySeesThemWhileThePageIsCropped() throws {
    let id = packet.firstPage
    try packet.add(Self.black, to: id)
    try packet.add(.remark("Mine", beside: CGRect(x: 100, y: 650, width: 20, height: 20)), to: id)
    try packet.crop([id: Self.kept])
    let page = packet.pages[0]
    #expect(page.blackoutCount == 0 && !page.hasBlackout && page.layers.isEmpty && packet.heldBack.isEmpty)
    #expect(packet.page(with: Self.black.id) == nil && page[Self.black.id] == nil && packet.keeps(Self.black.id))
    #expect(page.mark(at: CGPoint(x: 100, y: 605), within: 500) == nil)
    #expect(!Export.isPicturesOnly(packet.pages))
    let copy = try Export.data(for: [page])
    #expect(try LastLook.report(on: copy, for: .init(pages: [page], hidden: .on([page]))).blackAreas == 0)
    // One that isn't seen can't be changed either, whoever still knows of it.
    #expect(throws: Problem.unusableMark) { try packet.add(Self.black, to: id) }
    packet.delete(marks: [Self.black.id])
    packet.putBack(Self.black.id)
    #expect(packet.pages[0].cutOff.count == 2)
  }

  @Test mutating func aSecondCropAddsToThemAndUndoTakesEachStepBack() throws {
    let id = packet.firstPage
    let before = packet.pages[0].look
    let inside = Mark.box(CGRect(x: 100, y: 150, width: 40, height: 40))
    for mark in [Self.black, inside] { try packet.add(mark, to: id) }
    try packet.crop([id: Self.kept])
    #expect(packet.pages[0].marks.map(\.id) == [inside.id])
    try packet.crop([id: CGRect(x: 0, y: 200, width: 400, height: 200)])
    #expect(packet.pages[0].marks.isEmpty && packet.pages[0].cutOff.map(\.id) == [Self.black.id, inside.id])
    let late = Mark.box(CGRect(x: 10, y: 10, width: 30, height: 30))
    try packet.add(late, to: id)
    packet.uncrop([id])
    #expect(packet.pages[0].marks.map(\.id) == [Self.black.id, inside.id, late.id])
    #expect(packet.pages[0][late.id]?.frame == CGRect(x: 60, y: 310, width: 30, height: 30))
    let shown = packet.pages[0].marks
    for left in [[late.id], [], [inside.id], [Self.black.id, inside.id]] {
      packet.undo()
      #expect(packet.pages[0].marks.map(\.id) == left)
    }
    #expect(packet.pages[0].marks == [Self.black, inside] && packet.pages[0].look == before)
    for _ in 0..<4 { packet.redo() }
    #expect(packet.pages[0].marks == shown && packet.pages[0].cutOff.isEmpty)
  }

  /// What was written on something whited out lies on it again, and not under it.
  @Test mutating func theyLieAmongTheOthersAsTheyDid() throws {
    let id = packet.firstPage
    let white = Mark.whiteOut(Self.black.frame, paper: .white)
    let line = Mark.line(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 100, y: 710))
    let last = Mark.box(CGRect(x: 80, y: 695, width: 20, height: 20))
    for mark in [line, white, last] { try packet.add(mark, to: id) }
    try packet.crop([id: Self.kept])
    #expect(packet.pages[0].marks.map(\.id) == [line.id])
    // One is taken away from under it and put back meanwhile.
    packet.delete(marks: [line.id])
    packet.undo()
    var kept = try reopened(packet)
    kept.uncrop([id])
    packet.uncrop([id])
    for packet in [packet, kept] { #expect(packet.pages[0].marks.map(\.id) == [line.id, white.id, last.id]) }
  }

  // MARK: Somebody meant to hide the words

  @Test mutating func theWordsUnderThemAreStillLookedFor() throws {
    try packet.add(Self.black, to: packet.firstPage)
    try packet.crop([packet.firstPage: Self.kept])
    let text = "Passport \(Self.number)"
    #expect(Hidden(in: packet).words.map(\.text) == [text])
    let copy = try Export.data(for: packet.pages)
    let found = file.withPage(2) { page -> CGRect? in
      let text = (page.string ?? "") as NSString
      return page.selection(for: text.range(of: Self.number))?.bounds(for: page)
    }
    let there = LastLook.Place(
      page: packet.pages[2].id, areas: [try #require(found ?? nil)], text: text, said: Self.number, isWhole: false)
    for places in [[], [there]] {
      let report = try LastLook.report(
        on: copy, for: .init(pages: packet.pages, hidden: .on(packet.pages, knowing: places)))
      #expect(report.alsoWritten == [.init(page: 3, text: text, part: places.isEmpty ? nil : Self.number)])
    }
  }

  /// Whatever becomes of the page with the black, what is under it was meant to be hidden.
  @Test(arguments: ["there", "left out", "cut off", "deleted"])
  func wordsThatAreBlackOnAnotherPageAreLookedForInSomePages(_ page: String) throws {
    var packet = packet
    try packet.add(.blackout(Self.black.frame, text: Self.number), to: packet.firstPage)
    switch page {
    case "left out": try packet.takeOut(packet.firstPage)
    case "deleted": try packet.delete(pages: [packet.firstPage])
    case "cut off": try packet.crop([packet.firstPage: Self.kept])
    default: break
    }
    let last = try #require(packet.pages.last)
    let copy = try Export.data(for: [last])
    func report(_ packet: Packet) throws -> CopyReport {
      try LastLook.report(on: copy, for: .init(pages: [last], hidden: Hidden(in: packet)))
    }
    // One that was deleted for good has no say any more.
    #expect(try report(packet).alsoWritten == (page == "deleted" ? [] : [.init(page: 1, text: Self.number)]))
    #expect(try report(self.packet).alsoWritten.isEmpty)
  }

  /// The straight picture only has what was left of the page, so nobody can read there what was cut off.
  @Test(arguments: ["cut off", "cut through", "inside"], [false, true])
  func theWordsAreKnownOnceThePageWasLaidStraight(_ place: String, isOld: Bool) throws {
    var packet = packet
    let id = packet.firstPage
    try packet.add(Self.black, to: id)
    let top: CGFloat = ["cut off": 600, "cut through": 705, "inside": 780][place] ?? 0
    try packet.crop([id: CGRect(x: 0, y: 0, width: 612, height: top)])
    let picture = try PagePicture(PagesTests.picture(400, 500))
    try packet.replace(id, with: picture, size: packet.pages[0].size) { $0.applying(.init(rotationAngle: 0.01)) }
    let text = place == "inside" ? nil : Self.black.blackout?.text
    func texts(_ packet: Packet) -> [String?] {
      (packet.pages[0].marks + packet.pages[0].cutOff).map { $0.blackout?.text }
    }
    #expect(texts(packet) == [text] && packet.pages[0].marks.isEmpty == (place == "cut off"))
    // Also in another sitting, and if 0.9.1 has read it: that is better than nothing.
    var kept = try #require(JSONSerialization.jsonObject(with: packet.savedWork.data()) as? [String: Any])
    if isOld { kept["reader"] = nil }
    let back = try Packet(
      restoring: SavedWork(reading: JSONSerialization.data(withJSONObject: kept)), files: packet.sources,
      pictures: [picture.digest: picture.data])
    #expect(texts(back) == [text])
    #expect(Hidden(in: back).pagesToRead.isEmpty == (text != nil))
  }

  // MARK: Saved work

  @Test mutating func onlyWorkWithSomeNeedsTheNewVersion() throws {
    let id = packet.firstPage
    try packet.crop([id: Self.kept])
    let without = try packet.savedWork.data()
    #expect(packet.savedWork.version == 3 && !String(decoding: without, as: UTF8.self).contains("cutOff"))
    #expect(try Packet(restoring: SavedWork(reading: without), files: [file]).pages[0].isTrimmed)
    packet.undo()
    try packet.add(Self.black, to: id)
    try packet.crop([id: Self.kept])
    #expect(packet.savedWork.version == 4, "an app that drops them without a word must not open it")
    let back = try reopened(packet)
    #expect(back.savedWork == packet.savedWork && back.pages[0].cutOff == packet.pages[0].cutOff)
  }

  @Test mutating func believesNothingThatCannotBeTrue() throws {
    let id = packet.firstPage
    let inside = Mark.box(CGRect(x: 100, y: 150, width: 40, height: 40))
    for mark in [Self.black, inside] { try packet.add(mark, to: id) }
    try packet.crop([id: Self.kept])
    let page = packet.savedWork.pages[0]
    let cut = try #require(page.cutOff?.first)
    func restoring(_ marks: [Mark], _ cutOff: [SavedWork.SavedCutOff]) throws {
      let page = SavedWork.SavedPage(
        id: page.id, sheet: page.sheet, original: nil, isHeld: false, isGone: nil, trim: page.trim, marks: marks,
        cutOff: cutOff)
      _ = try Packet(restoring: SavedWork(sources: packet.savedWork.sources, pages: [page]), files: [file])
    }
    try restoring(page.marks, [cut])
    let nowhere = Mark.blackout(CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10))
    let far = Mark.blackout(CGRect(x: 90_000, y: 0, width: 10, height: 10))
    let wordy = Mark.blackout(Self.black.frame, text: String(repeating: "a", count: Limits.coveredTextLength + 1))
    for (marks, cutOff) in [
      (page.marks, [.init(mark: cut.mark, place: 2)]), (page.marks, [.init(mark: cut.mark, place: -1)]),
      (page.marks, [cut, cut]), (page.marks, [.init(mark: page.marks[0], place: 0)]),
      (page.marks, [.init(mark: nowhere, place: 0)]), (page.marks, [.init(mark: far, place: 0)]),
      (page.marks, [.init(mark: wordy, place: 0)]),
      // Said to be seen, and lies beside the page.
      (page.marks + [cut.mark], []),
      (page.marks, (0..<Limits.marksPerPage).map { .init(mark: Mark.box(Self.black.frame), place: $0) }),
    ] as [([Mark], [SavedWork.SavedCutOff])] {
      #expect(throws: Problem.savedWorkDamaged) { try restoring(marks, cutOff) }
    }
  }

  @Test mutating func aPageHasOneLimitForAll() throws {
    let id = packet.firstPage
    for _ in 0..<Limits.marksPerPage { try packet.add(.box(Self.black.frame), to: id) }
    try packet.crop([id: Self.kept])
    #expect(throws: Problem.tooManyMarks) { try packet.add(.box(CGRect(x: 9, y: 9, width: 9, height: 9)), to: id) }
  }

  // MARK: Another version

  private func fitted(
    _ pages: [String], size: String = "612 792", isKnown: Bool = true
  ) throws -> (packet: Packet, fitted: FittedWork) {
    var raw = RawPDF.pages(pages)
    raw.objects[1] = raw.objects[1].replacing("612 792", with: size)
    let new = try folder.open(raw.data, as: "new.pdf")
    let (old, fresh) = (Packet(file).pages, Packet(new).pages)
    let work = try packet.savedWork.fitted(
      to: Packet(new), insteadOf: file.digest,
      known: isKnown ? (old.map(PageLikeness.init), fresh.map(PageLikeness.init)) : ([], []))
    return (try Packet(restoring: work.work, files: [new]), work)
  }

  @Test mutating func goToAnotherVersionWithTheirPage() throws {
    let (id, line) = (packet.firstPage, "Passport \(Self.number)")
    try packet.add(Self.black, to: id)
    packet.turn([id])
    try packet.crop([id: CGRect(x: 100, y: 50, width: 500, height: 400)])
    #expect(packet.pages[0].cutOff.count == 1)
    var (new, work) = try fitted(["Cover", line, "Nobody at all"])
    #expect(work.left == 0 && work.doubtfulBlack.isEmpty && work.lostBlack == 0)
    let index = try #require(new.index(of: id))
    #expect(
      new.pages[index].source?.index == 1 && new.pages[index].cutOff.map(\.frame) == packet.pages[0].cutOff.map(\.frame)
    )
    new.uncrop([id])
    try saysNothing(new.pages[index])

    (new, work) = try fitted([line, "Nobody at all"], isKnown: false)
    #expect(work.doubtfulBlack == [id], "nobody knows whether it lies over the same words")
    (_, work) = try fitted(["Nobody at all"])
    #expect(work.lostBlack == 1 && work.left == 2, "what it covered may stand on another page now")
  }

  @Test mutating func comeBackWhereThePartThatWasKeptIsMissing() throws {
    let id = packet.firstPage
    let low = Mark.blackout(CGRect(x: 20, y: 30, width: 60, height: 20), text: "Low")
    let gone = Mark.blackout(CGRect(x: 400, y: 30, width: 60, height: 20), text: "Gone")
    let seen = Mark.box(CGRect(x: 40, y: 90, width: 100, height: 50))
    for mark in [low, gone, seen] { try packet.add(mark, to: id) }
    try packet.crop([id: CGRect(x: 30, y: 80, width: 400, height: 500)])
    let (new, work) = try fitted(["Passport \(Self.number)", "Nobody at all", "It was"], size: "200 200")
    #expect(!new.pages[0].isTrimmed && new.pages[0].cutOff.isEmpty && work.left == 1)
    #expect(
      new.pages[0].marks.map(\.id) == [low.id, seen.id] && new.pages[0].marks.map(\.frame) == [low.frame, seen.frame])
  }
}
