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
  func old() throws -> Packet {
    let work = KnownFormTests.file.deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "0.9.4/w-9-work.json")
    return try Packet(
      restoring: SavedWork(reading: Data(contentsOf: work)), files: [SourceFile(opening: KnownFormTests.file)],
      pictures: [:])
  }

  /// The page with a name in some blanks and a tick in some boxes, the way the app sets them.
  private static func page(_ page: Page, writtenIn blanks: [FormBlank]) throws -> Page {
    var packet = Packet(everyPage: [page], sources: [])
    for blank in blanks {
      let value = blank.kind == .tick ? "✓" : "Nora"
      let set = AnswerSetting.placement(of: value, in: blank, on: page)
      guard let place = set.place else { continue }
      try packet.add(
        Mark(.answer(Answer(value, place: place, area: set.area ?? blank.area, blank: blank.id))), to: page.id)
    }
    return packet.pages[0]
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
    // What can be no place stays as it is.
    let strange: Set<String> = ["line 1e300 20", "line nan inf", "tick 1", "straight", "line 1 2 3 4"]
    said.ignored = [page.id: strange]
    said.follow(page) { $0 }
    #expect(said.ignored[page.id] == strange && straight.named(asOn: page, said) == straight)
  }

  @Test("Where somebody once made a blank and filled it in, no other one is asked for, unless it is a line to sign")
  func ownBlank() async throws {
    let page = Packet(try SourceFile(opening: KnownFormTests.file)).pages[0]
    let found = try await FormFinder().read(page, isAsked: true).blanks
    /// What is found after somebody has made a blank at a point, where none was known, and typed a name in it.
    func blanks(afterTypingAt point: CGPoint) throws -> [FormBlank] {
      let own = FormBlank(
        id: "added 1", kind: .line, area: CGRect(x: point.x, y: point.y - 4, width: 200, height: 20),
        name: "Added by you", isOptional: true)
      var said = WorkState.Blanks()
      said.added = [page.id: [own]]
      #expect(found.named(asOn: page, said) == found, "nothing is in it yet")
      return try found.named(asOn: Self.page(page, writtenIn: [own]), said)
    }
    // A little over the line for the address.
    let without = try blanks(afterTypingAt: CGPoint(x: 80, y: 494))
    #expect(found.filter { !without.contains($0) }.map(\.name).map { $0.prefix(7) } == ["Address"])
    // This one was meant to go as well, because 0.9.4 didn't find it. But then a name that is typed near a line to sign
    // takes that line away, and a form that nobody has signed is ready to send. So it is asked for once more.
    #expect(try blanks(afterTypingAt: CGPoint(x: 130, y: 200)) == found)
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

  @Test("An answer counts for the blank in which it stands, and not for the next one that has its name by now")
  func neighbour() throws {
    func blank(_ id: String, _ name: String, _ y: CGFloat) -> FormBlank {
      FormBlank(id: id, kind: .line, area: CGRect(x: 100, y: y, width: 200, height: 14), name: name)
    }
    let page = Packet(try SourceFile.blank(CGSize(width: 612, height: 792))).pages[0]
    let before = [blank("line 200 407", "Name", 418), blank("line 200 389", "Street", 400)]
    // Everything lies 18 points further up now, which is just the way from one line to the next.
    let found = [blank("line 200 425", "Name", 418), blank("line 200 407", "Street", 400)]
    let one = found.named(asOn: try Self.page(page, writtenIn: [before[0]]), WorkState.Blanks())
    #expect(one.map(\.name) == ["Name", "Street"] && one[0].id == "line 200 407" && one[1].id != one[0].id)
    // What is typed in the other one by its new name is still in that one the next time, also if the first is empty again.
    let both = try Self.page(page, writtenIn: [before[0], one[1]])
    #expect(found.named(asOn: both, WorkState.Blanks()).map(\.id) == one.map(\.id))
    #expect(found.named(asOn: try Self.page(page, writtenIn: [one[1]]), WorkState.Blanks())[1].id == one[1].id)
    // And nobody needs it, if that is what was said.
    var said = WorkState.Blanks()
    said.ignored = [page.id: [one[1].id]]
    #expect(found.named(asOn: try Self.page(page, writtenIn: [before[0]]), said).map(\.id) == one.map(\.id))
    // An answer that stands in none of them counts for none.
    let away = blank("line 200 407", "Nothing", 100)
    let none = found.named(asOn: try Self.page(page, writtenIn: [away]), WorkState.Blanks())
    #expect(none[0] == found[0] && none[1].id != "line 200 407")
  }

  @Test("A room beside a label that 0.9.4 found counts as long as the page is as it was in its file")
  func roomsOf094() throws {
    var packet = Packet(try SourceFile.blank(CGSize(width: 612, height: 792)))
    let id = packet.pages[0].id
    var said = WorkState.Blanks()
    said.ignored = [id: ["room 302 255"]]
    let found = [FormBlank(id: "a", kind: .line, area: CGRect(x: 230, y: 240, width: 140, height: 24), name: "City")]
    #expect(found.named(asOn: packet.pages[0], said)[0].id == "room 302 255")
    try packet.crop([id: CGRect(x: 0, y: 10, width: 612, height: 782)])
    #expect(found.named(asOn: packet.pages[0], said) == found)
    packet.uncrop([id])
    packet.turn([id])
    #expect(found.named(asOn: packet.pages[0], said) == found)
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

/// A line to sign never goes and never counts as done because of something that was typed, said or kept about another
/// blank. Otherwise a form that nobody has signed is ready to send.
extension SamePlacesTests {
  nonisolated static let papers: [String: @Sendable () throws -> Data] = [
    "agreement": Papers.agreement, "application": Papers.application, "consent": Papers.consent,
    "employment": Papers.employment, "flatmates": { Papers.flatmates() }, "form": Papers.form,
    "lease": { Papers.lease(tenant: "Nora Ellis", hasBareLine: true) }, "long": { Papers.longForm(1) },
    "office": Papers.office, "shared": { Papers.shared() }, "tax": Papers.taxForm, "tenants": Papers.threeTenants,
    "tenants under each other": { Papers.tenantsUnderEachOther() }, "two to sign": Papers.twoToSign,
    "unnamed": Papers.unnamed, "W-9": { try Data(contentsOf: KnownFormTests.file) },
  ]

  /// The same page in other ways.
  private static func ways(_ page: Page) throws -> [(name: String, page: Page)] {
    var ways: [(String, Page)] = []
    for turns in 0..<4 {
      var packet = Packet(everyPage: [page], sources: [])
      packet.turn([page.id], by: QuarterTurn(turns))
      ways.append(("turned \(turns) times", packet.pages[0]))
    }
    let size = page.size
    for (foot, top, left) in [(60, 0, 0), (75, 0, 0), (90, 0, 0), (36, 60, 40)] {
      var packet = Packet(everyPage: [page], sources: [])
      let (foot, top, left) = (CGFloat(foot), CGFloat(top), CGFloat(left))
      try packet.crop([
        page.id: CGRect(x: left, y: foot, width: size.width - left, height: size.height - foot - top)
      ])
      ways.append(("cropped \(foot) \(top) \(left)", packet.pages[0]))
    }
    return ways
  }

  private static func toSign(_ blanks: [FormBlank], but said: Set<String> = []) -> [CGRect] {
    blanks.filter { $0.kind == .signature && !said.contains($0.id) }.map(\.area)
  }

  @Test(
    "Nothing that is typed or said about other blanks takes a line to sign away, however the page is turned or cropped",
    .serialized, arguments: papers.keys.sorted())
  func linesToSignStay(_ name: String) async throws {
    let make = try #require(Self.papers[name])
    let paper = try make()
    let finder = FormFinder()
    for page in Packet(try SourceFile(contents: paper, from: URL(filePath: "/nowhere/\(name).pdf"))).pages {
      let blanks = try await finder.read(page, isAsked: true).blanks
      let others = blanks.filter { $0.kind != .signature }
      guard !blanks.isEmpty else { continue }
      // A blank of one's own a little under each of them, as after a click that was meant for it.
      let own = blanks.filter { $0.kind != .tick }.flatMap { blank in
        [2.5, 4, 5, 7].map { under in
          FormBlank(
            id: "added \(blank.id)", kind: .line,
            area: CGRect(x: blank.area.minX + 6, y: blank.area.minY - under - 4, width: 200, height: 20),
            name: "Added by you", isOptional: true, longest: 200)
        }
      }
      let filled = try Self.page(page, writtenIn: others)
      for (empty, full) in zip(try Self.ways(page), try Self.ways(filled)) {
        let found = try await finder.read(empty.page, isAsked: true).blanks
        let toSign = Self.toSign(found)
        let there = "\(name), \(empty.name)"
        // An answer in each of the others, and each still in its own.
        let named = found.named(asOn: full.page, WorkState.Blanks())
        #expect(Self.toSign(named) == toSign, "\(there), filled in")
        #expect(Set(named.map(\.id)).count == named.count, "\(there)")
        let answers = Set(full.page.marks.compactMap(\.answer?.blank))
        let left = Set(named.filter { !answers.contains($0.id) }.map(\.name))
        #expect(left.isDisjoint(with: others.map(\.name)), "\(there), asked again for \(left)")
        // Each of the others isn't needed, one after another.
        for blank in others {
          var said = WorkState.Blanks()
          said.ignored = [page.id: [blank.id]]
          let named = found.named(asOn: empty.page, said)
          #expect(Self.toSign(named, but: [blank.id]) == toSign, "\(there), \(blank.name) isn’t needed")
          let gone = named.filter { $0.id == blank.id }
          #expect(gone.allSatisfy { $0.name == blank.name }, "\(there), \(gone.map(\.name)) went for \(blank.name)")
        }
      }
      for under in own {
        var said = WorkState.Blanks()
        said.added = [page.id: [under]]
        let empty = try Self.page(page, writtenIn: [under])
        #expect(Self.toSign(blanks.named(asOn: empty, said)) == Self.toSign(blanks), "\(name), typed under a line")
        // A blank that has an answer stays as well.
        let full = try Self.page(filled, writtenIn: [under])
        #expect(blanks.named(asOn: full, said).map(\.id) == blanks.map(\.id), "\(name), typed under an answer")
      }
    }
  }

  @Test(
    "Nor when a scan is laid straight, and what was filled in on it counts for the same blanks and for no others",
    .serialized, arguments: [("form", 5.0), ("tax", -4)])
  func linesToSignStayOnAScan(_ name: String, _ lean: Double) async throws {
    let make = try #require(Self.papers[name])
    let paper = try make()
    let picture = try PagePicture(ScannedForm.picture(of: paper, leaning: lean, withTerms: true))
    let page = try Packet([picture]).pages[0]
    let finder = FormFinder()
    let crooked = try await finder.read(page, isAsked: true).blanks
    let others = crooked.filter { $0.kind != .signature }
    let straight = try #require(try await PDFKitReader().straightened(page))
    func laidStraight(_ page: Page) throws -> Page {
      var packet = Packet(everyPage: [page], sources: [])
      try packet.replace(page.id, with: straight.picture, size: straight.size, movingMarksBy: straight.move)
      return packet.pages[0]
    }
    let empty = try laidStraight(page)
    let found = try await finder.read(empty, isAsked: true).blanks
    #expect(!others.isEmpty && Set(found.map(\.id)).isDisjoint(with: crooked.map(\.id)))
    #expect(name != "tax" || Self.toSign(crooked).count == 1 && Self.toSign(found).count == 1)
    let named = found.named(asOn: try laidStraight(Self.page(page, writtenIn: others)), WorkState.Blanks())
    #expect(Self.toSign(named) == Self.toSign(found) && Set(named.map(\.id)).count == named.count)
    for blank in others where !blank.isOptional {
      #expect(named.first { $0.id == blank.id }?.name == blank.name, "\(blank.name)")
      var said = WorkState.Blanks()
      said.ignored = [page.id: [blank.id]]
      said.follow(page, straight.move)
      let left = found.named(asOn: empty, said)
      let gone = left.filter { said.ignored[page.id]?.contains($0.id) == true }
      #expect(gone.map(\.name) == [blank.name], "\(blank.name) isn’t needed")
      // The same with what was said on the straight page, once the sheet is as it was.
      said.ignored = [page.id: [try #require(found.first { $0.name == blank.name }).id]]
      said.goBack(to: try #require(empty.beforeStraightening), straight.moveBack)
      let back = crooked.named(asOn: page, said)
      let goneThere = back.filter { said.ignored[page.id]?.contains($0.id) == true }
      #expect(goneThere.map(\.name) == [blank.name], "\(blank.name) isn’t needed there either")
      #expect(Self.toSign(back, but: said.ignored[page.id] ?? []) == Self.toSign(crooked))
      #expect(Self.toSign(left, but: said.ignored[page.id] ?? []) == Self.toSign(found))
    }
  }
}

extension WindowTests {
  @Test("A form that nobody has signed is never ready to send, also after a name was typed right under the line")
  func unsignedIsNeverReady() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.taxForm(), named: "Tax.pdf")
      let first = Sitting(at: shelf.place, readsForms: true)
      let hand = first.hand
      try #require(hand.open(file))
      let model = hand.model
      model.askForBlanks()
      try #require(hand.wait(60) { model.lookedThrough.isEmpty && model.allBlanks.count == 5 })
      for (place, blank) in model.allBlanks where blank.kind != .signature { #expect(model.write("Nora", in: place)) }
      #expect(model.waitingCount == 1 && model.placesToSign.count == 1)
      // Under the line for the name, which has its answer, and under the one to sign.
      model.choose(.fill)
      for (x, y) in [(200.0, 144.5), (260, 306.5)] {
        let marks = model.packet.pages[0].marks.count
        hand.click(hand.onPage(0, x, y))
        try #require(hand.wait(60) { model.typing != nil })
        hand.type("Nora Ellis")
        hand.press(.escape)
        #expect(hand.wait(60) { model.typing == nil && model.packet.pages[0].marks.count == marks + 1 })
      }
      /// Everything is still there: five blanks that were found and two that were made.
      @MainActor func check(_ model: DocumentModel, _ when: Comment) {
        #expect(model.placesToSign.count == 1 && model.waitingCount == 1, when)
        #expect(model.head.title == "One thing left", when)
        #expect(model.allBlanks.count == 7 && model.packet.pages[0].marks.count == 6, when)
        #expect(model.allBlanks.count { model.answer(in: $0.place)?.answer != nil } == 6, when)
      }
      check(model, "right after it")
      model.turnPages([model.packet.pages[0].id])
      #expect(hand.wait(60) { model.packet.pages[0].turn.count == 1 && model.lookedThrough.isEmpty })
      check(model, "turned")
      model.undo()
      #expect(hand.wait(60) { model.packet.pages[0].turn.count == 0 && model.lookedThrough.isEmpty })
      check(model, "turned back")
      #expect(first.quit())
      let second = Sitting(at: shelf.place, readsForms: true)
      defer { second.quit() }
      try #require(second.hand.open(file))
      let again = second.hand.model
      again.askForBlanks()
      try #require(second.hand.wait(60) { again.lookedThrough.isEmpty && !again.allBlanks.isEmpty })
      check(again, "opened again")
    }
  }

  @Test("After a crop the blank that isn't needed is still that one, and the box to sign in waits")
  func notNeededStaysAfterACrop() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "office-\(UUID().uuidString).pdf")
      try Papers.office().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      try #require(hand.open(file))
      let model = hand.model
      let page = model.packet.pages[0]
      model.askForBlanks()
      try #require(hand.wait(60) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      let names = model.blanks(on: page.id).map(\.name)
      let date = try #require(model.allBlanks.first { $0.blank.date != nil })
      #expect(names.contains("Sign within border") && date.place.page == page.id)
      model.ignore(date.place)
      let left = names.filter { $0 != date.blank.name }
      #expect(model.blanks(on: page.id).map(\.name) == left && left.count == names.count - 1)
      for foot in [60.0, 75, 90] {
        model.cropping = CropFrame(
          page: page.id, box: .box(CGRect(x: 0, y: foot, width: page.size.width, height: page.size.height - foot)))
        model.crop(isEverywhere: false)
        #expect(hand.wait(60) { model.packet.pages[0].isTrimmed && model.lookedThrough.isEmpty })
        #expect(model.blanks(on: page.id).map(\.name) == left && model.placesToSign.count == 1, "\(foot) from the foot")
        model.undo()
        #expect(hand.wait(60) { !model.packet.pages[0].isTrimmed && model.lookedThrough.isEmpty })
        #expect(model.blanks(on: page.id).map(\.name) == left)
      }
    }
  }

  @Test("What wasn't needed on a scan that 0.9.4 has laid straight isn't asked for, nor after Remove Straightening")
  func straightenedIn094() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString).pdf")
    try ScannedForm.file(leaning: 3).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    var packet = Packet(try SourceFile(opening: file))
    let page = packet.pages[0]
    let crooked = try await FormFinder().read(page, isAsked: true).blanks
    let name = "Your name"
    try #require(crooked.contains { $0.name == name && !$0.isOptional })
    var said = WorkState.Blanks()
    said.ignored = [page.id: Set(crooked.filter { $0.name != name }.map(\.id))]
    let straight = try #require(try await PDFKitReader().straightened(page))
    try packet.replace(page.id, with: straight.picture, size: straight.size, movingMarksBy: straight.move)
    packet.turn([page.id])
    // What isn't found on the crooked page can't have been said of anything.
    let all = try await FormFinder().read(packet.pages[0], isAsked: true).blanks.filter { !$0.isOptional }.map(\.name)
    let left = all.filter { straight in straight == name || !crooked.contains { $0.name == straight } }
    #expect(all.count - left.count >= 3, "\(left) of \(all)")
    let memory = try await Self.kept(packet, of: file, said)
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(memory)))
      defer { hand.close() }
      try #require(hand.open(file))
      let model = hand.model
      try #require(hand.wait(60) { model.packet.pages[0].hasOriginal })
      model.askForBlanks()
      try #require(hand.wait(60) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      @MainActor func waiting() -> [String] {
        model.allBlanks.filter { model.waits($0.blank, at: $0.place) }.map(\.blank.name)
      }
      #expect(waiting() == left)
      model.useOriginals([page.id])
      try #require(hand.wait(60) { !model.packet.pages[0].hasOriginal && model.lookedThrough.isEmpty })
      #expect(waiting() == [name])
      model.undo()
      try #require(hand.wait(60) { model.packet.pages[0].hasOriginal && model.lookedThrough.isEmpty })
      #expect(waiting() == left)
    }
  }

  /// Work as 0.9.4 kept it, which didn't say which of it was there before.
  private static func kept(_ packet: Packet, of file: URL, _ blanks: WorkState.Blanks) async throws -> WorkInMemory {
    let memory = WorkInMemory(details: [:], signatures: [Writing.signature])
    let work = await memory.begin(try ReadFile(file).opened)
    var glance = WorkGlance()
    glance.hasWork = true
    var state = WorkState(
      document: packet.sources[0].digest, work: packet.savedWork, blanks: blanks, glance: glance)
    for picture in packet.pictures {
      state.added.append(
        WorkState.Added(id: try await work.attach(picture.data, named: ""), digest: picture.digest, name: ""))
    }
    work.update(state)
    try await work.close()
    return memory
  }

  private static func stroke(at height: CGFloat) -> Mark {
    let points = (0..<20).map { step in
      CGPoint(x: 140 + CGFloat(step) * 9, y: height + (step % 2 == 0 ? 0 : 14))
    }
    return Mark(.pen(Stroke(points)))
  }

  @Test(
    "Whoever signed a W-9 by hand in 0.9.4, which knew no line to sign there, isn't asked again, but a new stroke signs nothing",
    arguments: ["pen", "text", "own blank"])
  func signedByHandIn094(_ way: String) async throws {
    var packet = try SamePlacesTests().old()
    let page = packet.pages[0].id
    var said = WorkState.Blanks()
    let name: Mark
    switch way {
    case "pen": name = Self.stroke(at: 198)
    case "text": name = Mark(.text(TextNote("Nora Ellis", topLeft: CGPoint(x: 140, y: 211), width: 120, size: 11)))
    default:
      let area = CGRect(x: 140, y: 193, width: 200, height: 20)
      name = Mark(
        .answer(
          Answer(
            "Nora Ellis",
            place: .letters([Answer.Run("Nora Ellis", at: CGPoint(x: 142, y: 196.6))], size: 13, angle: 0),
            area: area, blank: "added 1")))
      said.added = [page: [FormBlank(id: "added 1", kind: .line, area: area, name: "Added by you", isOptional: true)]]
    }
    try packet.add(name, to: page)
    let memory = try await Self.kept(packet, of: KnownFormTests.file, said)
    try await Desk.onRunLoop {
      @MainActor func open(_ marks: Int) throws -> Hand {
        let hand = Hand(engines: .real(Keeper(memory)))
        try #require(hand.open(KnownFormTests.file))
        try #require(hand.wait(60) { hand.model.packet.pages[0].marks.count == marks })
        hand.model.askForBlanks()
        try #require(hand.wait(60) { hand.model.lookedThrough.isEmpty && !hand.model.allBlanks.isEmpty })
        return hand
      }
      let first = try open(23)
      #expect(first.model.placesToSign.count == 1 && first.model.waitingCount == 0, "\(first.model.head.title)")
      // Kept by this version, it still says which of it was there before.
      first.model.change { try $0.add(Mark(.box(CGRect(x: 300, y: 20, width: 40, height: 20))), to: page) }
      try #require(first.wait(60) { first.model.saver.standing == .kept })
      first.close()
      let second = try open(24)
      defer { second.close() }
      let model = second.model
      #expect(model.waitingCount == 0 && model.head.title == "Ready to send", "\(model.head.title)")
      // Without it nobody has signed, and a stroke that comes there now isn't a signature.
      model.change { $0.delete(marks: [name.id]) }
      #expect(model.waitingCount == 1 && model.placesToSign.count == 1)
      model.change { try $0.add(Self.stroke(at: 198), to: page) }
      #expect(model.waitingCount == 1)
    }
  }

  @Test(
    "At lines that only say Landlord or Tenant, the one that somebody signed by hand in 0.9.4 is done, and the others wait"
  )
  func signedOneOfThreeIn094() async throws {
    var packet = try SamePlacesTests.tenants()
    let page = packet.pages[0]
    let found = try await FormFinder().read(page, isAsked: true).blanks.filter { $0.isNewToSign == true }
    #expect(found.count == 4, "the landlord’s was no line to sign either")
    let last = try #require(found.last?.area)
    let line = (0..<20).map { CGPoint(x: last.minX + 20 + CGFloat($0) * 5, y: last.minY + ($0 % 2 == 0 ? 0 : 14)) }
    try packet.add(Mark(.pen(Stroke(line))), to: page.id)
    let file = KnownFormTests.file.deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "0.9.4/tenants.pdf")
    let memory = try await Self.kept(packet, of: file, WorkState.Blanks())
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(memory)))
      defer { hand.close() }
      try #require(hand.open(file))
      try #require(hand.wait(60) { hand.model.packet.pages[0].marks.count == 2 })
      hand.model.askForBlanks()
      try #require(hand.wait(60) { hand.model.lookedThrough.isEmpty && hand.model.allBlanks.count == 4 })
      let model = hand.model
      #expect(model.allBlanks.map(\.blank.kind) == [.signature, .line, .signature, .signature])
      #expect(model.allBlanks.map { model.isEmpty($0.blank, at: $0.place) } == [true, false, true, false])
    }
  }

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
      #expect(hand.wait(60) { model.lookedThrough.isEmpty && model.allBlanks.count == 4 })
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
