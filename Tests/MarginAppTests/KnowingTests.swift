import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What is known of the pages is kept, and brought up to date only for those that something was done to. Whatever is done,
/// in whatever order, it has to be what one finds by going through all pages from the beginning.
@MainActor
struct FreshCount {
  let model: DocumentModel
  /// Nobody knows in which order something was held back in an earlier sitting.
  var knowsWhatCameLast = true

  private var pages: [Page] { model.packet.pages }
  private var marks: [Mark] { pages.flatMap(\.marks) }

  private func waits(_ page: Page) -> [FormBlank] {
    model.blanks(on: page).filter { model.waits($0, at: BlankPlace(page: page.id, blank: $0.id)) }
  }

  private var totals: KnownPages.Totals {
    var totals = KnownPages.Totals()
    totals.pages = pages.count
    totals.read = pages.count { model.blanks[$0.id] != nil }
    totals.bare = pages.count { model.blanks[$0.id]?.isEmpty == true && model.blankChanges.added[$0.id] == nil }
    totals.withBlanks = pages.count { page in
      model.blankChanges.added[page.id]?.isEmpty == false || model.blanks(on: page).contains { !$0.isOptional }
    }
    totals.asking = pages.count { model.blanks(on: $0).contains { !$0.isOptional } }
    totals.waiting = pages.count { !waits($0).isEmpty }
    totals.waitingNotes = pages.reduce(0) { count, page in
      var asked: Set<String> = []
      let waiting = Set(waits(page).map(\.id))
      return count
        + model.blanks(on: page).count { blank in
          (blank.choice.map { asked.insert($0.id).inserted } ?? true) && waiting.contains(blank.id)
        }
    }
    totals.blackouts = marks.count(where: \.isBlackout)
    totals.withFound = pages.count { $0.marks.contains { $0.blackout?.kind != nil } }
    totals.marked = pages.count { !$0.marks.isEmpty || !$0.cutOff.isEmpty }
    totals.withAnswers = pages.count { $0.marks.contains { $0.answer != nil } }
    totals.withRemark = pages.count { $0.marks.contains { $0.remark != nil } }
    totals.withOwn = pages.count { $0.marks.contains { $0.highlight != nil || $0.remark != nil } }
    totals.commented = pages.count { !model.commentFacts(on: $0).isEmpty }
    totals.crooked = pages.count { !model.crookedFacts(on: $0).isEmpty }
    return totals
  }

  /// Every note, as it is made from the beginning: what waits, what is black, what was written, and what others wrote.
  private var notes: [NoteFact] {
    let proposed = Dictionary(proposals.map { ($0.place, $0.value) }, uniquingKeysWith: { a, _ in a })
    let waiting = pages.flatMap { page -> [NoteFact] in
      let facts = model.facts(of: page)
      let here = facts.blanks.map { ($0.id, proposed[BlankPlace(page: page.id, blank: $0.id)]) }
      return model.waitingFacts(on: page.id, facts, Dictionary(here) { a, _ in a }.compactMapValues { $0 })
    }
    return waiting + pages.flatMap(model.heldFacts) + pages.flatMap { model.ownFacts(on: $0) }
      + pages.flatMap(model.commentFacts) + pages.flatMap(model.crookedFacts)
  }

  /// A value is proposed once, unless two blanks ask for the same.
  private var proposals: [(place: BlankPlace, value: String)] {
    let all = pages.flatMap { page in model.blanks(on: page).map { (BlankPlace(page: page.id, blank: $0.id), $0) } }
      .filter { $0.1.kind != .tick && $0.1.kind != .signature }
    var given: [String: [(BlankPlace, FormBlank)]] = [:]
    for (place, blank) in all {
      if let value = model.answer(in: place)?.answer?.value, !value.isEmpty {
        given[value.lowercased(), default: []].append((place, blank))
      }
    }
    var found: [(place: BlankPlace, value: String)] = []
    for (place, blank) in all where model.waits(blank, at: place) {
      guard let value = model.suggestion(for: blank, at: place),
        given[value.lowercased()]?.allSatisfy({ model.isAlike(blank, at: place, $0.1, at: $0.0) }) != false
      else { continue }
      given[value.lowercased(), default: []].append((place, blank))
      found.append((place, value))
    }
    return found
  }

  func compare(_ what: String) {
    let known = model.known
    #expect(known.totals == totals, "\(what)")
    let signs = known.signs
    #expect(signs.isWaiting == (totals.waiting > 0) && signs.hasBlanks == (totals.withBlanks > 0), "\(what)")
    #expect(signs.hasFound == (totals.withFound > 0) && signs.isMarked == (totals.marked > 0), "\(what)")
    #expect(signs.hasRemarks == (totals.withRemark > 0) && signs.hasComments == (totals.commented > 0), "\(what)")
    #expect(model.noteFacts == notes, "\(what)")
    #expect(model.proposals().map(\.place) == proposals.map(\.place), "\(what)")
    #expect(model.proposals().map(\.value) == proposals.map(\.value), "\(what)")
    let blanks = pages.flatMap { page in
      model.blanks(on: page).map { (BlankPlace(page: page.id, blank: $0.id), $0) }
    }
    #expect(
      model.allBlanks.map(\.place) == blanks.map(\.0) && model.allBlanks.map(\.blank) == blanks.map(\.1), "\(what)")
    let lines = blanks.filter { $0.1.kind == .signature && model.waits($0.1, at: $0.0) }.map(\.0)
    #expect(model.linesToSign == lines, "\(what)")
    let signed = Set(lines.map(\.page))
    let dates = blanks.filter { place, blank in
      signed.contains(place.page) && blank.date?.isPlain == true && model.isEmpty(blank, at: place)
        && model.suggestion(for: blank, at: place) != nil
    }
    #expect(model.datesToSign.map(\.place) == dates.map(\.0), "\(what)")
    #expect(model.faces == pages.map(PageFace.init), "\(what)")
    #expect(model.stayingFaces == model.packet.heldPages.map(PageFace.init), "\(what)")
    // Everything that is held back, each of it once.
    let held = model.packet.heldBack.map(\.id)
    if knowsWhatCameLast {
      #expect(Set(model.heldInOrder) == Set(held) && model.heldInOrder.count == held.count, "\(what)")
    }
    let bookmarks = pages.enumerated().filter { $0.element.marks.contains { $0.isPlace && $0.remark == nil } }
    #expect(
      model.contents.filter { $0.item.kind == .bookmark }.map(\.item.page) == bookmarks.map { $0.offset + 1 }, "\(what)"
    )
    // And the margin says so, level with what it is about.
    guard let desk = model.desk as? DeskController else { return }
    #expect(desk.margin.notes.map(\.id) == notes.map(\.target.id), "\(what)")
    for (note, fact) in zip(desk.margin.notes, notes) {
      let index = model.packet.index(of: fact.beside.page) ?? 0
      let sheet = desk.currentLayout.sheets[index]
      #expect(sheet.id == fact.beside.page && note.place == "page \(index + 1)", "\(what)")
      let anchor = sheet.onDesk(CGPoint(x: 0, y: fact.beside.area.midY)).y - desk.currentLayout.paperTop
      #expect(abs(note.anchor - anchor) < 0.01, "\(what)")
    }
  }
}

extension WindowTests {
  /// Does something that a person could do, and says what.
  private static func doSomething(_ desk: Desk, _ random: inout SeededNumbers, _ gesture: Packet.Gesture?) -> String {
    let model = desk.model
    func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    let some = desk.pages.filter { _ in chance(0...2) == 0 }.map(\.id)
    guard let page = desk.pages.randomElement(using: &random) else { return "nothing" }
    let mark = page.marks.randomElement(using: &random)
    let area = CGRect(x: chance(40...400), y: chance(60...600), width: chance(30...120), height: chance(10...30))
    let blank = model.allBlanks.randomElement(using: &random)
    switch chance(0...27) {
    case 0: model.add(.box(area), to: page.id, during: gesture)
    case 1:
      let kinds: [String?] = [nil, PrivateKind.name.rawValue, PrivateKind.date.rawValue, PrivateKind.number.rawValue]
      let words = ["Nora Ellis", "12 May 1990", "Passport 5550104728", "555-0104,"]
      model.add(
        .blackout(area, text: words[chance(0...3)], reason: kinds[chance(0...3)]), to: page.id, during: gesture)
    case 2:
      var remark = Mark.remark("Ask about this", beside: area)
      if chance(0...2) == 0 { remark.remark = nil }
      model.add(remark, to: page.id, during: gesture)
    case 3:
      if let mark {
        model.move([mark.id], by: CGSize(width: chance(-60...60), height: chance(-60...60)), during: gesture ?? .init())
      }
    case 4:
      if let mark, let other = desk.pages.randomElement(using: &random), mark.canBeMoved {
        model.move([mark.id], by: .zero, to: other.id, during: gesture ?? .init())
      }
    case 5: if let mark { model.delete([mark.id]) }
    case 6, 7, 8:
      guard let blank, blank.blank.kind != .tick, blank.blank.kind != .signature else { return "nothing to fill" }
      let words = ["Nora Ellis", "555-0104", "a", "nora.ellis@example.com"]
      _ = model.write(words[chance(0...3)], in: blank.place)
      return "written"
    case 9: if let blank, blank.blank.kind == .tick { model.toggleTick(blank.place) }
    case 10: if let blank { model.ignore(blank.place) }
    case 11:
      let line = FormBlank(id: "own \(chance(0...9_999))", kind: .line, area: area, name: "Phone")
      model.blankChanges.added[page.id, default: []].append(line)
      model.desk?.handChanged()
    case 12: if some.count < desk.pages.count { model.holdBack(some) }
    case 13: if let held = model.packet.heldBack.randomElement(using: &random) { model.putBack(held.id) }
    case 14: model.movePages(some, to: chance(0...max(desk.pages.count - some.count, 0)))
    case 15: if desk.pages.count > 1 { model.delete(pages: [page.id]) }
    case 16: model.turnPages(some)
    case 17: model.insertBlankPage(after: page.id)
    case 18:
      model.insert([[desk.files.statement, desk.files.agreement][chance(0...1)]], at: chance(0...desk.pages.count))
      let count = desk.pages.count
      desk.hand.wait(5) { desk.pages.count != count }
      return "inserted"
    case 19: model.change { try $0.crop([page.id: CGRect(x: 60, y: 60, width: 420, height: 560)]) }
    case 20: model.change { $0.uncrop([page.id]) }
    case 21:
      if let blank { model.goToBlank(blank.place) }
      if chance(0...1) == 0 { desk.hand.type("N") }
      return "in hand"
    case 22: model.endTyping()
    case 23: model.person.set([.name: ["Nora Ellis", "Olive Penn"][chance(0...1)], .phone: "555-0104"])
    case 24:
      model.change { $0.setLabels(PageLabels(numbers: chance(0...1) == 0 ? nil : PageNumbers()), named: "Number") }
    case 25: model.currentPage.map { model.go(to: $0) }
    case 26 where chance(0...2) == 0 && model.canRevert:
      model.revert()
      desk.hand.wait(5) { !model.isReverting }
      return "reverted"
    default: desk.desk.show(chance(0...1) == 0 ? .larger : .smaller)
    }
    return "done"
  }

  @Test(
    "What is known of the pages is what a fresh count says, after long series of anything a person can do",
    arguments: 1...6)
  func knownIsWhatAFreshCountSays(_ seed: UInt64) async throws {
    try await Desk.work(seed % 2 == 0 ? .agreement : .form) { desk in
      let model = desk.model
      model.choose(.fill)
      #expect(desk.hand.wait(20) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      model.person.set([.name: "Nora Ellis", .phone: "555-0104", .birthDate: "12 May 1990"])
      desk.hand.settle(0.05)
      let count = FreshCount(model: model)
      count.compare("\(seed), at the beginning")
      var random = SeededNumbers(seed: seed)
      var gesture: Packet.Gesture?
      for step in 0..<90 {
        let what = Self.doSomething(desk, &random, gesture)
        // What was read meanwhile, and nothing that would take a moment to be seen.
        desk.hand.settle(0.002)
        count.compare("\(seed), \(step): \(what)")
        if Int.random(in: 0..<4, using: &random) == 0 { gesture = Bool.random(using: &random) ? .init() : nil }
        guard Int.random(in: 0..<5, using: &random) == 0 else { continue }
        let steps = Int.random(in: 1...5, using: &random)
        for way in [true, false] {
          for _ in 0..<steps {
            if way { model.undo() } else { model.redo() }
            count.compare("\(seed), \(step): \(way ? "undone" : "done again")")
          }
        }
      }
      while model.packet.canUndo {
        model.undo()
        count.compare("\(seed), at the end")
      }
    }
  }

  @Test("What comes back with earlier work, and with files that were joined, is counted as if it had always been there")
  func knownAfterComingBack() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.windows.join([shelf.files.form, shelf.files.agreement], in: first.hand.controller)
      #expect(first.hand.wait(20) { first.hand.controller.model?.beginning != nil })
      let model = first.model
      model.choose(.fill)
      #expect(first.hand.wait(20) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      FreshCount(model: model).compare("joined")
      let lines = model.allBlanks.filter { $0.blank.kind == .line }.prefix(2).map(\.place)
      #expect(model.write("Nora Ellis", in: lines[0]))
      model.ignore(lines[1])
      let pages = model.packet.pages.map(\.id)
      model.add(
        .blackout(
          CGRect(x: 60, y: 100, width: 90, height: 20), text: "5550104728", reason: PrivateKind.number.rawValue),
        to: pages[1])
      model.add(.remark("Ask about this", beside: CGRect(x: 500, y: 400, width: 30, height: 14)), to: pages[0])
      model.holdBack([pages[2]])
      FreshCount(model: model).compare("worked on")
      let totals = model.known.totals
      #expect(first.waitUntilKept() && first.quit())

      Settled.asksAboutWork = false
      defer { Settled.asksAboutWork = true }
      let second = shelf.sit()
      second.hand.open(shelf.files.form)
      let again = second.model
      #expect(second.hand.wait(20) { again.lookedThrough.isEmpty && again.known.totals == totals })
      FreshCount(model: again, knowsWhatCameLast: false).compare("brought back")
      again.revert()
      #expect(second.hand.wait { again.packet.isLike(again.original) && again.lookedThrough.isEmpty })
      FreshCount(model: again, knowsWhatCameLast: false).compare("reverted")
      again.undo()
      #expect(again.known.totals.blackouts == 1 && again.known.totals.withRemark == 1)
      #expect(second.hand.wait(20) { again.lookedThrough.isEmpty })
      FreshCount(model: again, knowsWhatCameLast: false).compare("reverted and undone")
      #expect(second.quit())
    }
  }
}

/// The same numbers each time, so that what went wrong can be seen again.
struct SeededNumbers: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return state ^ (state >> 33)
  }
}
