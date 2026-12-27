import AppKit
import DeskKit
import FormReading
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

  /// What somebody has to fill in, whoever that is.
  private func unfilled(_ page: Page) -> [FormBlank] {
    model.blanks(on: page).filter { blank in
      !blank.isOptional && model.isEmpty(blank, at: BlankPlace(page: page.id, blank: blank.id))
        && blank.choice.map { !model.isAnswered($0, on: page.id) } ?? true
    }
  }

  /// What of it is written or ticked, with one box for each question.
  private func asked(_ page: Page) -> [FormBlank] {
    var questions: Set<String> = []
    return unfilled(page).filter { blank in
      blank.kind != .signature && blank.choice.map { questions.insert($0.id).inserted } ?? true
    }
  }

  /// Whose line is whose, from the pages as they are now.
  private var signers: Signers {
    var lines: [Signers.Line] = []
    var dates: [Signers.DateLine] = []
    for page in pages {
      for blank in model.blanks(on: page) {
        let place = BlankPlace(page: page.id, blank: blank.id)
        let inUse = model.person.signatures.first.flatMap { Signature($0) }
        let name: Signature? =
          if case .signature(let placed)? = model.signature(on: place)?.kind { placed.signature } else { nil }
        let state: Signers.Line.State = name.map { $0 == inUse ? .signed : .signedByAnother } ?? .empty
        if blank.kind == .signature, !blank.isOptional || name != nil || blank.signer?.party != nil {
          lines.append(
            Signers.Line(
              place: place, signer: blank.signer, area: blank.area, state: state, isOptional: blank.isOptional))
        } else if blank.kind != .signature, blank.date?.isPlain == true {
          dates.append(Signers.DateLine(place: place, area: blank.area))
        }
      }
    }
    return Signers(
      lines, dates: dates, names: model.person.values(for: .name),
      isWhole: model.lookedThrough.isEmpty && model.unreadForms.isEmpty)
  }

  /// Whose line is whose is asked for all over the window, and each of those has to have the answer of now.
  private func compareSigners(_ signers: Signers, _ what: String) {
    #expect(model.linesToSign == signers.own, "\(what)")
    #expect(model.signers.others == signers.others && model.signers.waiting == signers.waiting, "\(what)")
    #expect(
      model.signers.names == signers.names && model.signers.left == signers.left
        && model.signers.asksWhose == signers.asksWhose, "\(what)")
    let dates = signers.ownDates.filter { place in
      model.blank(at: place).map { model.isEmpty($0, at: place) && model.suggestion(for: $0, at: place) != nil } == true
    }
    #expect(model.datesToSign.map(\.place) == dates, "\(what)")
    let notToPropose = signers.datesOfWaiting.union(signers.ownDates)
    #expect(
      model.fillable.map(\.place)
        == proposals(signers, isOnTheWay: true).map(\.place).filter { !notToPropose.contains($0) }, "\(what)")
    // One note for each question, and none for somebody else's line unless it is in hand.
    var asked: Set<String> = []
    let waiting = pages.flatMap { page in
      unfilled(page).filter { blank in
        !signers.others.contains(BlankPlace(page: page.id, blank: blank.id))
          && (blank.choice.map { asked.insert("\(page.id) \($0.id)").inserted } ?? true)
      }.map { BlankPlace(page: page.id, blank: $0.id) }
    }
    #expect(model.waitingCount(on: Set(pages.map(\.id))) == waiting.count, "\(what)")
    if model.activeBlank == nil {
      #expect(model.waitingCount == waiting.count, "\(what)")
      let noted = model.noteFacts.compactMap { if case .blank(let place) = $0.target { place } else { nil } }
      #expect(noted == waiting, "\(what)")
    }
    // What going through stops at, page by page, and how many that are.
    let notYet = signers.others.union(signers.datesOfWaiting.subtracting(signers.ownDates))
    let stops = pages.flatMap { page in self.asked(page).map { BlankPlace(page: page.id, blank: $0.id) } }
      .filter { !notYet.contains($0) }
    let known = model.blankPages.flatMap { page in
      (model.known[page].map { model.stops(on: page, $0) } ?? []).map { BlankPlace(page: page, blank: $0) }
    }
    #expect(known == stops && model.stopsLeft == stops.count, "\(what)")
    #expect(model.stopCount == stops.count + (signers.waiting.isEmpty ? 0 : 1), "\(what)")
    let now = GoingThrough.Seen(asked: model.known.askedChange, signers: model.signersKey)
    // A name that is told to the app in the settings meanwhile counts from the next stop on.
    if let through = model.goingThrough, through.seen == now { compareWalk(through, stops, signers, what) }
    let isOffered = model.headOffers.contains { $0.id == .sign }
    #expect(model.goingThrough != nil || isOffered == !signers.waiting.isEmpty, "\(what)")
    guard let desk = model.desk as? DeskController else { return }
    #expect(desk.margin.head == model.head, "\(what)")
    for page in pages where model.tool == .sign && model.pointedNote == nil && model.carried == nil {
      let lit = Set(desk.litBlanks(on: page.id).map { BlankPlace(page: page.id, blank: $0.blank.id) })
      #expect(lit.subtracting(model.activeBlank.map { [$0] } ?? []).isDisjoint(with: signers.others), "\(what)")
    }
  }

  /// Nobody is at a blank that is gone, and everything that waits has its number, as one reads.
  private func compareWalk(_ through: GoingThrough, _ stops: [BlankPlace], _ signers: Signers, _ what: String) {
    #expect(model.activeBlank.flatMap(model.blank(at:)) != nil, "\(what)")
    #expect(Set(stops).isSubset(of: through.stops) && Set(through.stops).count == through.stops.count, "\(what)")
    #expect((1...max(through.count, 1)).contains(through.position), "\(what)")
    func turns(_ places: [BlankPlace]) -> Int {
      let order = places.map { place in
        (model.packet.index(of: place.page) ?? 0) * 1_000
          + (((model.blanks[place.page] ?? []) + (model.blankChanges.added[place.page] ?? []))
            .firstIndex { $0.id == place.blank } ?? 0)
      }
      return zip(order, order.dropFirst()).count { $0 > $1 }
    }
    // What is done keeps its number, also when its page is read again and has its blanks in another order, or has lost one.
    let waiting = Set(stops)
    #expect(turns(through.stops.filter(waiting.contains)) <= 1, "it comes round to the beginning once: \(what)")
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
    totals.unfilled = pages.count { !unfilled($0).isEmpty }
    totals.namingSigners = pages.count { model.blanks(on: $0).contains { $0.signer != nil } }
    totals.unfilledNotes = pages.reduce(0) { count, page in
      var asked: Set<String> = []
      let waiting = Set(unfilled(page).map(\.id))
      return count
        + model.blanks(on: page).count { blank in
          (blank.choice.map { asked.insert($0.id).inserted } ?? true) && waiting.contains(blank.id)
        }
    }
    totals.asked = pages.reduce(0) { $0 + asked($1).count }
    totals.spare = pages.reduce(0) { count, page in
      let own = Set((model.blankChanges.added[page.id] ?? []).map(\.id))
      return count
        + model.blanks(on: page).count { blank in
          blank.isOptional && blank.kind != .tick && blank.kind != .signature && !own.contains(blank.id)
            && blank.name != Words.current.blanks.line && !blank.name.isEmpty
            && model.isEmpty(blank, at: BlankPlace(page: page.id, blank: blank.id))
        }
    }
    totals.blackouts = marks.count(where: \.isBlackout)
    totals.withFound = pages.count { $0.marks.contains { $0.blackout?.kind != nil } }
    totals.found = marks.count { $0.blackout?.kind != nil }
    totals.marked = pages.count { !$0.marks.isEmpty || !$0.cutOff.isEmpty }
    totals.withAnswers = pages.count { $0.marks.contains { $0.answer != nil } }
    totals.withRemark = pages.count { $0.marks.contains { $0.remark != nil } }
    totals.withOwn = pages.count { $0.marks.contains { $0.highlight != nil || $0.remark != nil } }
    totals.commented = pages.count { !model.commentFacts(on: $0).isEmpty }
    totals.crooked = pages.count { !model.crookedFacts(on: $0).isEmpty }
    return totals
  }

  /// Every note, as it is made from the beginning: what waits, what is black, what was written, and what others wrote.
  private func notes(_ signers: Signers) -> [NoteFact] {
    let proposed = Dictionary(
      proposals(signers, isOnTheWay: true).map { ($0.place, $0.value) }, uniquingKeysWith: { a, _ in a })
    let waiting = pages.flatMap { page -> [NoteFact] in
      let facts = model.facts(of: page)
      let here = facts.blanks.map { ($0.id, proposed[BlankPlace(page: page.id, blank: $0.id)]) }
      return model.waitingFacts(on: page.id, facts, Dictionary(here) { a, _ in a }.compactMapValues { $0 })
    }
    return waiting + pages.flatMap(model.heldFacts) + pages.flatMap { model.ownFacts(on: $0) }
      + pages.flatMap(model.commentFacts) + pages.flatMap(model.crookedFacts)
  }

  /// A value is proposed once, unless two blanks ask for the same.
  ///
  /// - Parameter isOnTheWay: Without those that somebody who goes through the blanks has left as they are.
  private func proposals(_ signers: Signers, isOnTheWay: Bool = false) -> [(place: BlankPlace, value: String)] {
    let left = isOnTheWay ? model.goingThrough?.decided ?? [] : []
    let all = pages.flatMap { page in model.blanks(on: page).map { (BlankPlace(page: page.id, blank: $0.id), $0) } }
      .filter { $0.1.kind != .tick && $0.1.kind != .signature }
    var given: [String: [(BlankPlace, FormBlank)]] = [:]
    for (place, blank) in all {
      if let value = model.answer(in: place)?.answer?.value, !value.isEmpty {
        given[value.lowercased(), default: []].append((place, blank))
      }
    }
    var found: [(place: BlankPlace, value: String)] = []
    let waiting = Set(pages.flatMap { page in unfilled(page).map { BlankPlace(page: page.id, blank: $0.id) } })
      .subtracting(signers.others).subtracting(left)
    for (place, blank) in all where waiting.contains(place) {
      guard let value = model.suggestion(for: blank, at: place),
        given[value.lowercased()]?.allSatisfy({ model.isAlike(blank, at: place, $0.1, at: $0.0) }) != false
      else { continue }
      given[value.lowercased(), default: []].append((place, blank))
      found.append((place, value))
    }
    return found
  }

  /// The bookmarks and the chapters, page by page.
  private var contents: [String] {
    pages.enumerated().flatMap { index, page -> [String] in
      let isBookmarked = page.marks.contains { $0.isPlace && $0.remark == nil }
      let title = model.pageTitles[page.id].flatMap { $0.isEmpty ? nil : $0 }
      let chapters = page.source.map { file, number in
        // A page that is there twice has its chapters where it comes last.
        let isLast = pages.last { $0.source.map { $0.file === file && $0.index == number } ?? false }?.id == page.id
        return isLast ? (model.chapters[ObjectIdentifier(file)] ?? []).filter { $0.page == number } : []
      }
      return (isBookmarked ? ["\(index + 1) \(title ?? Words.current.pages.page(index + 1))"] : [])
        + (chapters ?? []).map { "\(index + 1) \($0.title)" }
    }
  }

  func compare(_ what: String) {
    let known = model.known
    let signers = signers
    let (notes, proposals) = (notes(signers), proposals(signers))
    compareSigners(signers, what)
    #expect(known.totals == totals, "\(what)")
    let signs = known.signs
    #expect(signs.isUnfilled == (totals.unfilled > 0) && signs.hasBlanks == (totals.withBlanks > 0), "\(what)")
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
    #expect(model.faces == pages.map(PageFace.init), "\(what)")
    #expect(model.stayingFaces == model.packet.heldPages.map(PageFace.init), "\(what)")
    // Everything that is held back, each of it once.
    let held = model.packet.heldBack.map(\.id)
    if knowsWhatCameLast {
      #expect(Set(model.heldInOrder) == Set(held) && model.heldInOrder.count == held.count, "\(what)")
    }
    #expect(model.contents.map { "\($0.item.page) \($0.item.title)" } == contents, "\(what)")
    #expect(model.contents.map(\.page) == model.contents.map { pages[$0.item.page - 1].id }, "\(what)")
    // And the margin says so, level with what it is about.
    guard let desk = model.desk as? DeskController else { return }
    // While the paper changes its size the notes hold still. They are level once it rests, so it is put to rest.
    desk.finishFlight()
    desk.settleLead()
    #expect(desk.margin.notes.map(\.id) == notes.map(\.target.id), "\(what)")
    for (note, fact) in zip(desk.margin.notes, notes) {
      let index = model.packet.index(of: fact.beside.page) ?? 0
      let sheet = desk.currentLayout.sheets[index]
      #expect(sheet.id == fact.beside.page && note.place == "page \(index + 1)", "\(what)")
      let top = desk.currentLayout.paperTop
      var anchor = sheet.onDesk(CGPoint(x: 0, y: fact.beside.area.midY)).y - top
      if case .crooked = fact.target {
        // It is about all of its page, and stays beside that. From close by it would be too far down to be seen at first.
        anchor = min(anchor, sheet.frame.minY - top + MarginNote.mostUnderTheTop)
        #expect(note.stays == (sheet.frame.minY - top)...(sheet.frame.maxY - top), "\(what)")
      } else {
        #expect(note.stays == nil, "\(what)")
      }
      #expect(abs(note.anchor - anchor) < 0.01, "\(what)")
    }
  }
}

extension WindowTests {
  /// Something else is found on a page, or in a file, or said about all of them: everything that the margin follows and
  /// that isn't the pages themselves. Nothing but the desk is told of it here.
  private static func findSomething(_ desk: Desk, _ random: inout SeededNumbers) -> String {
    let model = desk.model
    func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    guard let page = desk.pages.randomElement(using: &random) else { return "nothing" }
    let area = CGRect(x: chance(40...400), y: chance(60...600), width: 120, height: 20)
    defer {
      // As whatever finds it does.
      model.stopsMayBeOther()
      model.desk?.handChanged()
    }
    switch chance(0...9) {
    case 0:
      let kinds: [FormBlank.Kind] = [.line, .tick, .signature]
      let blank = FormBlank(id: "found \(chance(0...9_999))", kind: kinds[chance(0...2)], area: area, name: "Email")
      model.blanks[page.id] = (model.blanks[page.id] ?? []) + [blank]
      return "a blank is found"
    case 1:
      model.blanks[page.id] = chance(0...1) == 0 ? [] : nil
      return "no blanks are found"
    case 2:
      model.crooked[page.id] = model.crooked[page.id] == nil ? page.look : nil
      return "a scan leans"
    case 3:
      guard let (file, index) = page.source else { return "nothing" }
      let some = (0..<chance(0...2)).map { PageComment(area: area, head: "Olive \($0)", text: "Is this so?") }
      model.comments[ObjectIdentifier(file), default: [:]][index] = some
      return "comments are read"
    case 4:
      guard let (file, index) = page.source else { return "nothing" }
      model.chapters[ObjectIdentifier(file)] = (0..<chance(0...3)).map {
        Chapter(title: "Chapter \($0)", level: 0, page: max(index - $0, 0))
      }
      return "chapters are read"
    case 5:
      model.pageTitles[page.id] = ["", "The first line"][chance(0...1)]
      return "a title is read"
    case 6:
      model.clearForms = model.clearForms.isEmpty ? [page.id] : []
      return "a page is clearly a form, or none is"
    case 7:
      model.blanksAreAsked.toggle()
      return "somebody asks for blanks, or doesn't"
    case 8:
      model.formLook.size = [nil, 9, 14][chance(0...2)]
      model.formLook.matches.toggle()
      return "answers look different"
    default:
      // Turned, it is another page to whoever reads it, so its words come once more.
      model.turnPages([page.id])
      model.texts.read(desk.pages.first { $0.id == page.id } ?? page)
      desk.hand.wait(5) { model.page(page.id).map { model.texts.text(on: $0) != nil } ?? true }
      return "its words are read"
    }
  }

  /// Does something that a person could do, and says what.
  private static func doSomething(_ desk: Desk, _ random: inout SeededNumbers, _ gesture: Packet.Gesture?) -> String {
    let model = desk.model
    func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    let some = desk.pages.filter { _ in chance(0...2) == 0 }.map(\.id)
    guard let page = desk.pages.randomElement(using: &random) else { return "nothing" }
    let mark = page.marks.randomElement(using: &random)
    let area = CGRect(x: chance(40...400), y: chance(60...600), width: chance(30...120), height: chance(10...30))
    let blank = model.allBlanks.randomElement(using: &random)
    switch chance(0...36) {
    case 33: model.goThrough()
    case 34, 35, 36:
      guard model.goingThrough != nil else {
        model.goThrough()
        return "going through"
      }
      switch chance(0...6) {
      case 0, 1: model.goOnThrough()
      case 2: model.goOnThrough(using: false)
      case 3: model.leaveEmpty()
      case 4: model.goBack()
      case 5: desk.hand.type("N")
      default: if let blank, blank.blank.kind == .tick { model.pressBox(blank.place) } else { model.undo() }
      }
      return "on the way"
    case 28:
      model.beginRemark(beside: CGFloat(chance(60...700)), on: page.id)
      model.typeRemark("Ask about this")
      model.endRemark()
      return "a note is written"
    case 29:
      if let remark = page.marks.first(where: { $0.remark != nil }) { model.write(beside: remark.id) }
      model.typeRemark(["", "Something else"][chance(0...1)])
      model.endRemark()
      return "a note is changed"
    case 30:
      model.highlight([(page.id, Highlight([area]))], .yellow)
      return "highlighted"
    case 31:
      var other = model.answerOptions
      let before = other
      other.size = chance(8...16)
      model.setAnswerOptions(other, from: before)
      return "the look of answers"
    case 32:
      // As many at once that it is worked out aside, and what comes next has it done first.
      let ids = desk.pages.map(\.id)
      model.change(many: DocumentModel.mostAtOnce + 1) { packet in
        for id in ids { try packet.add(.blackout(area, text: "555-0104", reason: PrivateKind.phone.rawValue), to: id) }
      } then: { _ in
      }
      return "a large step begins"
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

  @Test("The head says so as soon as the last page is read, also if nothing is to be filled in on that one")
  func headAfterTheLastPage() async throws {
    try await Desk.work(.form) { desk in
      let model = desk.model
      model.choose(.fill)
      #expect(desk.hand.wait(20) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      // One blank on all the pages, and it is filled in.
      for page in desk.pages { model.blanks[page.id] = [] }
      let first = desk.pages[0].id
      model.blanks[first] = [
        FormBlank(id: "one", kind: .line, area: CGRect(x: 60, y: 300, width: 200, height: 22), name: "Phone")
      ]
      _ = model.write("555-0104", in: BlankPlace(page: first, blank: "one"))
      #expect(model.waitingCount == 0)
      model.insertBlankPage()
      let page = try #require(model.packet.pages.first { model.blanks[$0.id] == nil })
      let before = model.head
      #expect(desk.desk.margin.head == before, "it isn't read yet")
      model.take(FormPage([]), on: page.id)
      #expect(model.head != before && desk.desk.margin.head == model.head)
    }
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
        // What was read meanwhile, and nothing that would take a moment to be seen. Sometimes that is more.
        desk.hand.settle(seed % 2 == 0 ? 0.002 : 0.06)
        count.compare("\(seed), \(step): \(what)")
        if Int.random(in: 0..<3, using: &random) == 0 {
          let found = Self.findSomething(desk, &random)
          count.compare("\(seed), \(step): \(what), \(found)")
        }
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

  /// Lines for some of several people on a page, each with a date beside it.
  private static func putLines(on page: Page.ID, _ model: DocumentModel, _ random: inout SeededNumbers) {
    let people = [
      nil, nil, Blank.Signer(party: "Tenant"), Blank.Signer(party: "Tenant"), Blank.Signer(party: "Landlord"),
      Blank.Signer(party: "Tenant", names: ["Nora Ellis"]), Blank.Signer(party: "Landlord", names: ["Olive Penn"]),
      Blank.Signer(party: "Tenant 1"), Blank.Signer(party: "Tenant 2"), Blank.Signer(names: ["Sam Reed"]),
      Blank.Signer(),
    ]
    model.blanks[page] = (0..<Int.random(in: 0...3, using: &random)).flatMap { row -> [FormBlank] in
      let y = 500 - CGFloat(row) * 120
      var line = FormBlank(
        id: "line \(row)", kind: .signature, area: CGRect(x: 60, y: y, width: 220, height: 26), name: "Signature")
      line.signer = people[Int.random(in: 0..<people.count, using: &random)]
      var date = FormBlank(
        id: "date \(row)", kind: .line, area: CGRect(x: 340, y: y, width: 150, height: 22), name: "Date")
      date.date = DateAsked(label: "Date", printed: "")
      return [line, date]
    }
  }

  /// Something about signing, or about which pages there are and what is known of them.
  private static func signSomething(_ desk: Desk, _ random: inout SeededNumbers) -> String {
    let model = desk.model
    let lines = model.allBlanks.filter { $0.blank.kind == .signature }.map(\.place)
    let pages = desk.pages.map(\.id)
    guard let page = pages.randomElement(using: &random) else { return "nothing" }
    switch Int.random(in: 0...13, using: &random) {
    case 0, 1, 2:
      guard let line = lines.randomElement(using: &random) else { return "nothing to sign" }
      model.sign(.blank(line))
      return "a line is signed"
    case 3, 4:
      model.take(.sign)
      model.hurry()
      return "all at once"
    case 5:
      let names = desk.pages.flatMap { $0.marks.filter(\.isSignature).map(\.id) }
      guard let name = names.randomElement(using: &random) else { return "nothing signed" }
      model.delete([name])
      return "a signature is taken away"
    case 6:
      let names = desk.pages.flatMap { $0.marks.filter(\.isSignature).map(\.id) }
      guard let name = names.randomElement(using: &random) else { return "nothing signed" }
      model.move(
        [name], by: CGSize(width: 0, height: [-120, 120][Int.random(in: 0...1, using: &random)]), during: .init())
      return "a signature is moved to another line"
    case 7:
      putLines(on: page, model, &random)
      model.desk?.handChanged()
      return "a page is read again, with other lines"
    case 8:
      if pages.count > 1 { model.delete(pages: [page]) }
      return "a page is deleted"
    case 9:
      model.movePages([page], to: Int.random(in: 0..<pages.count, using: &random))
      return "a page is moved"
    case 10:
      model.insert([desk.files.agreement], at: Int.random(in: 0...pages.count, using: &random))
      desk.hand.wait(5) { desk.pages.count != pages.count }
      for page in desk.pages.map(\.id) where !pages.contains(page) { putLines(on: page, model, &random) }
      model.desk?.handChanged()
      return "another document is added"
    case 11:
      if pages.count > 1 { model.holdBack([page]) }
      return "a page is left out"
    case 12:
      // The first of those that are kept is the one in use.
      if let other = model.person.signatures.last { model.person.prefer(other.id) }
      desk.hand.wait(2) { desk.desk.margin.head == model.head }
      desk.hand.settle(0.02)
      return "another signature is taken"
    default:
      model.person.set([.name: ["Nora Ellis", "Olive Penn", "Sam Reed"][Int.random(in: 0...2, using: &random)]])
      // The window hears of it a moment later, and then all of it says so.
      desk.hand.wait(2) { desk.desk.margin.head == model.head }
      desk.hand.settle(0.02)
      return "another name is kept"
    }
  }

  @Test(
    "Nobody is offered a line because of an old answer, whatever was signed, undone, moved, added or read again",
    arguments: 1...8)
  func whoseLinesStayTrue(_ seed: UInt64) async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let model = desk.model
      model.choose(.fill)
      #expect(desk.hand.wait(20) { model.lookedThrough.isEmpty })
      let strokes = Writing.signature.strokes
      #expect(model.person.add([strokes[0], strokes[1]]), "somebody else has one here as well")
      var random = SeededNumbers(seed: seed)
      for page in desk.pages { Self.putLines(on: page.id, model, &random) }
      model.desk?.handChanged()
      let count = FreshCount(model: model)
      count.compare("\(seed), at the beginning")
      for step in 0..<70 {
        let what = Self.signSomething(desk, &random)
        count.compare("\(seed), \(step): \(what)")
        desk.hand.settle(0.002)
        count.compare("\(seed), \(step): \(what), a moment later")
        guard Int.random(in: 0..<3, using: &random) == 0 else { continue }
        let steps = Int.random(in: 1...4, using: &random)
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
