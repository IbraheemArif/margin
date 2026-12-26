import MarginCore
import MarginUI

// The rows of the last look, the one thing that it asks for, and what is done about it.

/// What some pages have that the last look has a row for, as far as that is known before the copy was read back. A row that
/// says nothing about this copy isn't there.
@MainActor
struct LookFacts {
  /// Lines of the person that aren't signed.
  let unsigned: [BlankPlace]
  private let hasLines: Bool
  /// Blanks that wait, without those that are said in other ways.
  let blanks: Int
  /// Those that somebody went past while going through them.
  let leftEmpty: Int
  let questions: Int
  /// The same ones, and the dates that come with a signature that is missing. Nobody has to look at them.
  let notAsked: Set<BlankPlace>
  private let blackouts: Int
  let whiteouts: Int
  /// The numbers of the pages that are left out.
  let leftOut: [Int]
  /// What a copy can't take along: *Links, password*.
  let behind: String?

  init(of pages: [Page], in model: DocumentModel) {
    let ids = Set(pages.map(\.id))
    let quiet = model.signedByOthers(on: pages)
    unsigned = model.signers.waiting.filter { ids.contains($0.page) && !quiet.contains($0) }
    hasLines =
      pages.contains { $0.marks.contains(where: \.isSignature) }
      || model.allBlanks.contains {
        ids.contains($0.place.page) && $0.blank.kind == .signature && !$0.blank.isOptional
      }
    questions = model.unansweredCount(on: ids)
    let dates = unsigned.isEmpty ? [] : model.datesWithLines
    var (blanks, left, coming) = (0, Set<BlankPlace>(), Set<BlankPlace>())
    for page in model.blankPages where ids.contains(page) {
      guard let facts = model.known[page] else { continue }
      let waiting = model.waiting(on: page, facts)
      for blank in facts.blanks where waiting.contains(blank.id) && blank.choice == nil && blank.kind != .signature {
        let place = BlankPlace(page: page, blank: blank.id)
        if dates.contains(place) {
          coming.insert(place)
        } else if model.leftEmpty.contains(place) {
          left.insert(place)
        } else if !quiet.contains(place) {
          blanks += 1
        }
      }
    }
    (self.blanks, leftEmpty, notAsked) = (blanks, left.count, left.union(coming))
    blackouts = pages.reduce(0) { $0 + $1.marks.count(where: \.isBlackout) }
    whiteouts = pages.reduce(0) { $0 + $1.marks.count(where: \.isWhiteOut) }
    leftOut = model.numbersLeftOut
    behind = Self.staysBehind(pages)
  }

  /// What the rows will be called. Only what nobody can know before may still come between them.
  var names: [String] {
    let words = Words.current.look
    let rows: [(name: String, isThere: Bool)] = [
      (words.pages, true), (words.signed, hasLines), (words.blanksLeft, blanks + leftEmpty > 0),
      (words.noAnswer, questions > 0), (words.blackedOut, blackouts > 0), (words.leftOut, !leftOut.isEmpty),
      (words.whitedOut, whiteouts > 0), (words.behind.row, behind != nil), (words.size, true),
    ]
    return rows.filter(\.isThere).map(\.name)
  }

  private static func staysBehind(_ pages: [Page]) -> String? {
    let words = Words.current.look.behind
    let all = pages.reduce(into: Set<LeftBehind>()) { $0.formUnion($1.leavesBehind) }
    let names = LeftBehind.allCases.filter(all.contains).map { kind in
      switch kind {
      case .links: words.links
      case .contents: words.contents
      case .comments: words.comments
      case .fields: words.fields
      case .attachments: words.attachments
      case .signature: words.signature
      case .password: words.password
      }
    }.joined(separator: ", ")
    return names.isEmpty ? nil : names.prefix(1).uppercased() + names.dropFirst()
  }

  fileprivate func signedRow(_ report: CopyReport, _ ids: Set<Page.ID>, _ model: DocumentModel) -> LookRow? {
    guard hasLines || !report.signedPages.isEmpty else { return nil }
    let words = Words.current.look
    let isSigned = !report.signedPages.isEmpty
    let left = isSigned ? model.signers.left(on: ids.contains) : Signers.Left()
    return LookRow(
      words.signed,
      isSigned
        ? words.signedAs(
          words.pageNames(report.signedPages), left.isEmpty ? [] : model.signers.signed(on: ids.contains))
        : words.nobody,
      second: left.isEmpty ? nil : words.notSigned(left.others, left.more), needsLook: !unsigned.isEmpty,
      step: unsigned.isEmpty ? nil : .lines)
  }
}

extension DocumentModel {
  /// The pages that are left out of the copy, by their numbers in the whole document: among the pages that go they have
  /// none. Where only some pages were chosen, most of the others aren't in the copy either, and nobody left them out.
  fileprivate var numbersLeftOut: [Int] {
    guard sendingOnly == nil else { return [] }
    let held = Set(heldPages.map(\.id))
    return packet.pagesInOrder.enumerated().filter { held.contains($0.element.id) }.map { $0.offset + 1 }
  }

  /// Says what was read in the file, and not what was asked for.
  func state(of copy: CheckedCopy) -> LookState {
    let words = Words.current.look
    let report = copy.report
    let ids = Set(copy.pages.map(\.id))
    let facts = LookFacts(of: copy.pages, in: self)
    let blanks = max(facts.blanks, report.blanksLeft.count)
    let unseen = Set(report.unseenText.map(\.page)).sorted()
    let also = Set(copy.stillSays.map(\.page)).sorted()
    let unread = copy.hidden.unread(in: copy.pages)

    var rows = [LookRow(words.pages, words.pagesOf(report.pages, packet.pages.count + heldPageCount))]
    if let signed = facts.signedRow(report, ids, self) { rows.append(signed) }
    if blanks > 0 {
      rows.append(
        LookRow(
          words.blanksLeft, "\(blanks)", second: facts.leftEmpty > 0 ? words.leftEmpty(facts.leftEmpty, false) : nil,
          needsLook: true, step: .fillIn(count: blanks)))
    } else if facts.leftEmpty > 0 {
      // Somebody has decided that, so nobody has to look.
      rows.append(LookRow(words.blanksLeft, "\(facts.leftEmpty)", second: words.leftEmpty(facts.leftEmpty, true)))
    }
    if facts.questions > 0 {
      rows.append(
        LookRow(
          words.noAnswer, words.questions(facts.questions), needsLook: true, step: .answer(count: facts.questions)))
    }
    if let first = unseen.first {
      rows.append(LookRow(words.invisible, words.pageNames(unseen), needsLook: true, step: .show(page: first)))
    }
    if report.blackAreas > 0 {
      // That it is gone is only said if everything was looked for everywhere, and found nowhere.
      let isGone = also.isEmpty && unread.isEmpty
      rows.append(LookRow(words.blackedOut, words.areas(report.blackAreas, isGone)))
    }
    if !facts.leftOut.isEmpty { rows.append(LookRow(words.leftOut, words.pageNames(facts.leftOut))) }
    if facts.whiteouts > 0 { rows.append(LookRow(words.whitedOut, words.places(facts.whiteouts))) }
    if let first = also.first {
      rows.append(LookRow(words.alsoWritten, words.pageNames(also), needsLook: true, step: .show(page: first)))
    }
    // That nobody could look is something else than that nothing was found.
    if !unread.isEmpty {
      rows.append(
        .sentence(notRead(unread), needsLook: true, step: numberOfFirst(unread, in: copy).map(LookStep.show)))
    }
    if let behind = facts.behind { rows.append(LookRow(words.behind.row, behind)) }
    let fits = report.bytes <= Self.fitsInAnEmail
    rows.append(LookRow(words.size, words.bytes(report.bytes, fits), needsLook: !fits))

    // What is blacked out comes first. Nothing else can't be put right later.
    if !also.isEmpty {
      return .attention(rows, message: Self.message(of: copy.stillSays, on: also), steps: steps(about: also, in: copy))
    }
    // Blanks can be filled in with a pen, and what nobody sees isn't on paper.
    guard aim != .print else { return .ready(rows) }
    if blanks > 0 {
      return .attention(rows, message: words.blanksEmpty(blanks), steps: [.fillIn(count: blanks)])
    }
    if facts.questions > 0 {
      return .attention(rows, message: words.questionsOpen(facts.questions), steps: [.answer(count: facts.questions)])
    }
    if !facts.unsigned.isEmpty {
      let own = Set(signers.own)
      let pages = Set(facts.unsigned.map(\.page))
      let numbers = numbers(of: copy.pages.map(\.id).filter(pages.contains))
      return .attention(
        rows, message: words.notSignedYet(numbers, facts.unsigned.allSatisfy(own.contains)), steps: [.sign])
    }
    if let first = unseen.first {
      return .attention(rows, message: words.invisibleMessage(unseen), steps: [.show(page: first)])
    }
    return .ready(rows)
  }

  static let fitsInAnEmail = 20_000_000

  private func numberOfFirst(_ pages: [Page.ID], in copy: CheckedCopy) -> Int? {
    let pages = Set(pages)
    return copy.pages.first { pages.contains($0.id) }.flatMap { numbers(of: [$0.id]).first }
  }

  /// What was blacked out and is still said, in one sentence: by its name, or by the part of it that is left.
  private static func message(of left: [CopyReport.Words], on pages: [Int]) -> String {
    let words = Words.current.look
    if left.allSatisfy({ $0.part != nil }), let part = onlyOne(of: Set(left.compactMap(\.part))) {
      return words.alsoWrittenPart(part, pages)
    }
    return words.alsoWrittenMessage(onlyOne(of: Set(left.map(\.text))), pages)
  }

  /// What can be done about words that can still be read on some pages.
  private func steps(about pages: [Int], in copy: CheckedCopy) -> [LookStep] {
    // On a page that was left out, and picked all the same, nothing can be covered from here.
    let canCover = !placesToCover(in: copy).isEmpty
    var steps: [LookStep] = canCover ? [.blackOut] : pages.first.map { [.show(page: $0)] } ?? []
    if sendingOnly == nil, pages.count == 1, copy.pages.count > 1 { steps.append(.leaveOut(page: pages[0])) }
    return steps
  }

  // MARK: Doing it

  /// Does what a button or a row of the last look offers. Whatever changes the pages makes another copy, which is looked
  /// at as this one was, and nothing goes anywhere because of it.
  func goOn(with step: LookStep) {
    guard case .lastLook = sheet, !isSaving else { return }
    let pages = outgoingPages
    let copy = copyToSend
    func page(_ number: Int) -> Page.ID? {
      zip(numbers(of: pages.map(\.id)), pages).first { $0.0 == number }?.1.id
    }
    switch step {
    case .fillIn, .answer:
      closeSheet()
      goToFirst(on: pages) { blank, place in
        if case .answer = step { return blank.choice != nil }
        return blank.choice == nil && blank.kind != .signature && !leftEmpty.contains(place)
      }
    case .sign, .lines:
      let lines = LookFacts(of: pages, in: self).unsigned
      let isAll = sendingOnly == nil
      closeSheet()
      if case .sign = step, isAll { return signAll() }
      guard let first = lines.first else { return }
      choose(.sign, opensPad: false)
      goToBlank(first)
    case .blackOut:
      // If only a part of it could be done, the copy isn't what it was either.
      guard let copy, blackOutThereToo(in: copy) || copyToSend == nil else { return }
      send()
    case .leaveOut(let number):
      if let id = page(number), holdBack([id]) { send() }
    case .show(let number):
      let id = page(number)
      let place = copy.flatMap { copy in placesToCover(in: copy).first { $0.page == id } }
      leaveSheet()
      guard let id else { return }
      leaveGrid()
      look(at: id, place?.areas.first)
    }
  }

  private func goToFirst(on pages: [Page], where isMeant: (FormBlank, BlankPlace) -> Bool) {
    let ids = Set(pages.map(\.id))
    let waiting = allBlanks.filter { ids.contains($0.place.page) && waits($0.blank, at: $0.place) }
    if let first = waiting.first(where: { isMeant($0.blank, $0.place) }) ?? waiting.first { goToBlank(first.place) }
  }

  /// Notes which blanks somebody went past while going through them, and wrote nothing in. It is asked after each stop.
  func noteLeftEmpty(since before: GoingThrough?) {
    guard let goingThrough, goingThrough.decided.count > before?.decided.count ?? 0 else { return }
    for place in goingThrough.decided.subtracting(before?.decided ?? []) {
      if let blank = blank(at: place), isEmpty(blank, at: place) { leftEmpty.insert(place) }
    }
  }
}
