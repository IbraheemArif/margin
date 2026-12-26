import CoreGraphics
import DeskKit
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// The name of a blank is made of its place. When the rules get better, some blanks have other names than in older work,
/// and what was said about them has to be found all the same.
@Suite("Blanks that have another name than before")
struct SamePlacesTests {
  /// A W-9 with something in each blank that 0.9.4 found on it, as 0.9.4 kept it. The file never changes.
  private func old() throws -> Packet {
    let work = KnownFormTests.file.deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "0.9.4/w-9-work.json")
    return try Packet(
      restoring: SavedWork(reading: Data(contentsOf: work)), files: [SourceFile(opening: KnownFormTests.file)],
      pictures: [:])
  }

  private func answer(_ value: String, in blank: String, _ area: CGRect) -> Mark {
    let place = Answer.Place.letters(
      [Answer.Run(value, at: CGPoint(x: area.minX + 2, y: area.minY + 3))], size: 9, angle: 0)
    return Mark(.answer(Answer(value, place: place, area: area, blank: blank)))
  }

  @Test("No blank that 0.9.4 filled in on a W-9 is asked for again, and each answer is still in its own")
  func keptWork() async throws {
    let page = try old().pages[0]
    let answers = page.marks.compactMap(\.answer)
    #expect(answers.count == 22)
    let found = try await FormFinder().read(page, isAsked: true).blanks
    // These two are called something else by now, or this says nothing.
    #expect(Set(found.map(\.id)).isDisjoint(with: ["room 493 199", "line 306 451"]))
    let blanks = found.named(asOn: page, WorkState.Blanks())
    #expect(blanks.map(\.name) == found.map(\.name) && Set(blanks.map(\.id)).count == blanks.count)
    let filled = Set(answers.compactMap(\.blank))
    // There was no line to sign.
    #expect(blanks.filter { !filled.contains($0.id) }.map(\.kind) == [.signature])
    for blank in blanks where filled.contains(blank.id) {
      let answer = try #require(answers.first { $0.blank == blank.id })
      #expect(
        blank.area.insetBy(dx: -2, dy: -2).contains(CGPoint(x: answer.area.midX, y: answer.area.midY)), "\(blank.name)")
    }
    #expect(blanks.first { $0.date != nil }?.id == "room 493 199")
  }

  @Test("What wasn't needed still isn't, and everything else keeps its name")
  func ignored() async throws {
    let page = try KnownFormTests.page()
    let found = try await FormFinder().read(page, isAsked: true).blanks
    var said = WorkState.Blanks()
    said.ignored = [page.id: ["room 493 199", "line 317 669", "line 538 427", "tick 2 2", "something else"]]
    let blanks = found.named(asOn: page, said)
    let date = try #require(blanks.first { $0.date != nil })
    #expect(date.id == "room 493 199")
    #expect(blanks.filter { $0.date == nil }.map(\.id) == found.filter { $0.date == nil }.map(\.id))
  }

  @Test("On a page that was laid straight they are looked for where they went, and not where they were")
  func ignoredOnAStraightPage() throws {
    func blank(_ name: String, _ y: CGFloat) -> FormBlank {
      FormBlank(id: name, kind: .line, area: CGRect(x: 100, y: y, width: 200, height: 14), name: name)
    }
    var packet = Packet(try SourceFile.blank(CGSize(width: 612, height: 792)))
    let page = packet.pages[0]
    var said = WorkState.Blanks()
    said.ignored = [page.id: ["line 200 407"]]
    // The next line is where this one was.
    let straight = [blank("line 200 425", 418), blank("line 200 407 ", 400)]
    #expect(straight.named(asOn: page, said).map(\.id) == ["line 200 425", "line 200 407"])

    let picture = try PagePicture(ScannedForm.picture(of: Papers.form()))
    said.follow(page) { CGPoint(x: $0.x, y: $0.y + 18) }
    try packet.replace(page.id, with: picture, size: page.size, movingMarksBy: { $0 })
    #expect(straight.named(asOn: packet.pages[0], said).map(\.id) == ["straight line 200 425", "line 200 407 "])
    // Undo has the page as it was, and the name from before is still there.
    packet.undo()
    #expect(straight.named(asOn: packet.pages[0], said).map(\.id) == ["line 200 425", "line 200 407"])
    // Once more, now that nothing is said of it any more.
    said.ignored[page.id]?.remove("line 200 407")
    said.follow(page) { $0 }
    #expect(said.ignored[page.id] == nil)
  }

  @Test("Where somebody once made a blank and filled it in, no other one is asked for")
  func ownBlank() async throws {
    var packet = Packet(try SourceFile(opening: KnownFormTests.file))
    let page = packet.pages[0]
    let own = FormBlank(
      id: "added 1", kind: .line, area: CGRect(x: 130, y: 196, width: 200, height: 20), name: "Added by you",
      isOptional: true)
    var said = WorkState.Blanks()
    said.added = [page.id: [own]]
    let found = try await FormFinder().read(page, isAsked: true).blanks
    #expect(found.named(asOn: page, said).contains { $0.kind == .signature }, "nothing is in it yet")
    try packet.add(answer("Nora Ellis", in: own.id, own.area), to: page.id)
    let blanks = found.named(asOn: packet.pages[0], said)
    #expect(blanks.count == found.count - 1 && !blanks.contains { $0.kind == .signature })
  }

  @Test("Whoever wrote on what is a line to sign now isn't asked to sign it, and two answers never share a blank")
  func lineToSign() async throws {
    var packet = Packet(try SourceFile(opening: KnownFormTests.file))
    let page = packet.pages[0]
    try packet.add(
      answer("Nora Ellis", in: "line 250 203", CGRect(x: 120, y: 194, width: 260, height: 18)), to: page.id)
    try packet.add(answer("Nora", in: "line 180 203", CGRect(x: 120, y: 194, width: 120, height: 18)), to: page.id)
    let found = try await FormFinder().read(page, isAsked: true).blanks
    let blanks = found.named(asOn: packet.pages[0], WorkState.Blanks())
    #expect(!blanks.contains { $0.kind == .signature } && Set(blanks.map(\.id)).count == found.count)
    #expect(blanks.count { ["line 250 203", "line 180 203"].contains($0.id) } == 1)
    // Something far away from every blank belongs to none of them.
    var other = Packet(try SourceFile(opening: KnownFormTests.file))
    try other.add(
      answer("Nora", in: "line 300 80", CGRect(x: 200, y: 70, width: 200, height: 18)), to: other.pages[0].id)
    #expect(found.named(asOn: other.pages[0], WorkState.Blanks()).map(\.id) == found.map(\.id))
  }

  /// Three lines with only *Tenant* under each. 0.9.4 took them for lines to type in, and somebody typed a name on the
  /// first of them there.
  static func tenants() throws -> Packet {
    let folder = KnownFormTests.file.deletingLastPathComponent().deletingLastPathComponent().appending(path: "0.9.4")
    return try Packet(
      restoring: SavedWork(reading: Data(contentsOf: folder.appending(path: "tenants-work.json"))),
      files: [SourceFile(opening: folder.appending(path: "tenants.pdf"))], pictures: [:])
  }

  @Test("A name that was typed on a line that says only Tenant stays an answer, and the other lines are to be signed")
  func typedOnATenantLine() async throws {
    let page = try Self.tenants().pages[0]
    let answer = try #require(page.marks.first?.answer)
    #expect(answer.value == "Nora Ellis" && answer.blank?.hasPrefix("line ") == true)
    let found = try await FormFinder().read(page, isAsked: true).blanks
    #expect(
      found.map(\.kind) == [.signature, .signature, .signature, .signature] && !found.contains { $0.id == answer.blank }
    )
    let blanks = found.named(asOn: page, WorkState.Blanks())
    #expect(blanks.map(\.kind) == [.signature, .line, .signature, .signature] && blanks[1].id == answer.blank)
  }
}

extension WindowTests {
  @Test("In work of 0.9.4 nobody signs over a name that was typed on such a line, and it isn't asked for again")
  func workOf094WithATenantLine() async throws {
    try await Desk.onRunLoop {
      let work = WorkInMemory(details: [:], signatures: [Writing.signature])
      let hand = Hand(engines: .real(Keeper(work)))
      defer { hand.close() }
      let old = try SamePlacesTests.tenants()
      let file = KnownFormTests.file.deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "0.9.4/tenants.pdf")
      #expect(hand.open(file))
      let model = hand.model
      // As it is when kept work comes back.
      model.showChange(model.replacePages(with: old), moves: false)
      model.askForBlanks()
      #expect(hand.wait(20) { model.lookedThrough.isEmpty && model.allBlanks.count == 4 })
      let blanks = model.allBlanks
      #expect(blanks.map(\.blank.kind) == [.signature, .line, .signature, .signature])
      #expect(!model.isWaiting(blanks[1].place) && model.answer(in: blanks[1].place)?.answer?.value == "Nora Ellis")
      let place = hand.onPage(0, blanks[1].blank.area.midX, 792 - blanks[1].blank.area.midY)
      // A click goes into the answer, with nothing in hand and with Sign, and signs nothing.
      model.choose(nil)
      hand.click(place)
      #expect(model.typing?.target == .blank(blanks[1].place))
      hand.press(.escape)
      hand.press(.escape)
      model.choose(.sign)
      let name = try #require(model.answer(in: blanks[1].place)?.frame)
      hand.click(hand.onPage(0, name.midX, 792 - name.midY))
      #expect(model.packet.pages[0].marks.count == 1 && model.sheet == nil, "\(model.packet.pages[0].marks.count)")
      // The line under it is signed as any other.
      model.choose(nil)
      hand.click(hand.onPage(0, blanks[2].blank.area.midX, 792 - blanks[2].blank.area.midY))
      #expect(model.signature(on: blanks[2].place) != nil && model.answer(in: blanks[1].place) != nil)
    }
  }
}
