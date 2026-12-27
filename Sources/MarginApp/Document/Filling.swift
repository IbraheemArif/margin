import AppKit
import FormReading
import Foundation
import MarginCore
import MarginUI

// Blanks and what is written in them.

extension DocumentModel {
  // MARK: Finding them

  /// Reads the pages that haven't been read yet, or look different since.
  func readNewPages() {
    var new = packet.pages.filter { readLooks[$0.id] != $0.look }
    guard !new.isEmpty else { return }
    if let here = new.firstIndex(where: { $0.id == currentPage }) { new = Array(new[here...] + new[..<here]) }
    for page in new { readLooks[page.id] = page.look }
    lookedThrough.formUnion(new.map(\.id))
    // What was filled in before is gone on with.
    if known.totals.withAnswers > 0, !blanksAreAsked {
      blanksAreAsked = true
      // It has heard of the pages already, and reading them all can take a while.
      desk?.handChanged()
    }
    // Until they are read nobody can say that there are no blanks, nor sign everything at once: somebody else may sign
    // on one of them.
    if tool == .fill || !signers.waiting.isEmpty { desk?.handChanged() }
    let isAsked = blanksAreAsked
    let before = reading
    if isAsked { sayIfLookingTakesLong() }
    // Reading hundreds of pages must not slow down drawing the one that is looked at.
    reading = Task(priority: .utility) { [engines, weak self] in
      await before?.value
      for page in new {
        guard !Task.isCancelled else { return }
        do {
          let found = try await engines.forms.read(page, isAsked: isAsked)
          self?.take(found, on: page.id)
        } catch { self?.readLooks[page.id] = nil }
        self?.lookedThrough.remove(page.id)
      }
      self?.finishReading()
    }
  }

  /// On a scan it can take a second for a page, and nobody may take that for a page without blanks.
  private func sayIfLookingTakesLong() {
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(400))
      guard let self, !lookedThrough.isEmpty else { return }
      looksForBlanks = true
      desk?.handChanged()
    }
  }

  /// Somebody has Fill in in hand, every page was looked through, and there is no blank on any.
  var saysNoBlanks: Bool {
    tool == .fill && !looksForBlanks && blanksAreAsked && lookedThrough.isEmpty && unreadForms.isEmpty
      && known.totals.bare == known.totals.pages
  }

  /// Someone wants to fill something in, so every blank is shown, and looked for where that was put off. What is in
  /// view comes first.
  func askForBlanks() {
    guard !blanksAreAsked else { return }
    blanksAreAsked = true
    desk?.handChanged()
    readWhatWasLeftOut()
  }

  private func readWhatWasLeftOut() {
    guard blanksAreAsked, !unreadForms.isEmpty else { return }
    for page in unreadForms { readLooks[page] = nil }
    unreadForms = []
    readNewPages()
  }

  /// Whether what was found is shown. On a letter or a report nobody wants to see where a rule thinks one could write.
  private var showsBlanks: Bool { blanksAreAsked || !clearForms.isEmpty }

  func take(_ read: FormPage, on page: Page.ID) {
    let (before, knewAll) = (known.blanksChange, knowsAllBlanks)
    if read.isLeftOut { unreadForms.insert(page) } else { unreadForms.remove(page) }
    if read.isClearlyForm != clearForms.contains(page) {
      if read.isClearlyForm { clearForms.insert(page) } else { clearForms.remove(page) }
    }
    blanks[page] = self.page(page).map { read.blanks.named(asOn: $0, blankChanges) } ?? read.blanks
    stopsMayBeOther()
    // Most pages have none, and saying so for each of five hundred would take a while.
    if known.blanksChange != before {
      desk?.handChanged()
      useEarly()
    } else if knowsAllBlanks != knewAll {
      // With the last of them it is known that nothing is left to do, also if that one has none.
      desk?.handChanged()
    }
  }

  /// Blanks that were found are shown from now on, or aren't any more. That is about every page that has some.
  func followShowing() {
    guard showsBlanks != showedBlanks else { return }
    showedBlanks = showsBlanks
    know(blanks.pages { !$0.isEmpty })
  }

  /// Filling is what a form is for, so its tool is picked up without being asked.
  private func finishReading() {
    looksForBlanks = false
    // Only now is it known what is left to do, also if the last pages have no blanks.
    defer { desk?.handChanged() }
    // Someone may have asked while pages were being read that nobody had asked for.
    readWhatWasLeftOut()
    // Whose line is whose is certain only now.
    stopsMayBeOther()
    useEarly()
    guard tool == nil, selectedMarks.isEmpty, !hasSelectedWords, sheet == nil, !packet.canUndo,
      // A question to tick is no reason to take the tool that writes.
      firstBlank(where: { $0.kind != .signature && $0.kind != .tick && !$0.isOptional }) != nil
    else { return }
    tool = .fill
    tookFillItself = true
  }

  /// Whether there is anything to fill in, or was before it was filled in.
  var hasBlanks: Bool { known.signs.hasBlanks }

  /// The blanks on a page with what the person said about them.
  public func blanks(on page: Page.ID) -> [FormBlank] {
    self.page(page).map(blanks(on:)) ?? []
  }

  /// The same for a page at hand, so that going through all of them doesn't look for each one among the others.
  func blanks(on shown: Page) -> [FormBlank] {
    // Whoever shows them has to hear when there are others.
    _ = known.blanksChange
    let page = shown.id
    let ignored = blankChanges.ignored[page] ?? []
    let found =
      showsBlanks ? (blanks[page] ?? []).filter { !ignored.contains($0.id) }.map { dressed($0, on: shown) } : []
    guard let added = blankChanges.added[page] else { return found }
    return found
      + added.map { blank in
        var blank = dressed(blank, on: shown)
        // It may have grown with what is written in it.
        blank.area =
          shown.marks.first { $0.answer?.blank == blank.id }?.frame
          ?? blank.area.applying(shown.fromFile)
        return blank
      }
  }

  public func blank(at place: BlankPlace) -> FormBlank? {
    blanks(on: place.page).first { $0.id == place.blank }
  }

  var allBlanks: [(place: BlankPlace, blank: FormBlank)] {
    blankPages.flatMap { page in (known[page]?.blanks ?? []).map { (BlankPlace(page: page, blank: $0.id), $0) } }
  }

  func firstBlank(where isWanted: (FormBlank) -> Bool) -> BlankPlace? {
    for page in blankPages {
      if let blank = known[page]?.blanks.first(where: isWanted) { return BlankPlace(page: page, blank: blank.id) }
    }
    return nil
  }

  // MARK: What is in them

  /// A page that is sent.
  func page(_ id: Page.ID) -> Page? { packet.page(id) }

  /// The answer in a blank, if something was filled in.
  public func answer(in place: BlankPlace) -> Mark? {
    page(place.page)?.marks.first { $0.answer?.blank == place.blank }
  }

  /// Whether nothing was done about a blank yet. A signature on its line fills it, and so do words
  /// that were written there with Text. A line to sign takes a signature, unless `earlierMarks` say that it was done.
  func isEmpty(_ blank: FormBlank, at place: BlankPlace) -> Bool {
    page(place.page).map { isEmpty(blank, on: $0, among: blanks(on: $0)) } ?? false
  }

  /// - Parameter all: The blanks of the page. A signature stands on the one that it is nearest to.
  func isEmpty(_ blank: FormBlank, on page: Page, among all: @autoclosure () -> [FormBlank]) -> Bool {
    if page.marks.isEmpty { return true }
    if blank.kind == .signature {
      let all = all()
      return signature(on: blank.id, of: page, among: all) == nil
        && !blank.wasDone(by: earlierMarks, on: page, among: all)
    }
    return !page.marks.contains {
      $0.answer?.blank == blank.id || $0.note?.stands(in: blank.area) == true || $0.isDrawn(in: blank.area)
    }
  }

  /// Whether one of the boxes that answer a question has its tick.
  func isAnswered(_ choice: FormBlank.Choice, on page: Page.ID) -> Bool {
    blanks(on: page).contains {
      $0.choice?.id == choice.id && !isEmpty($0, at: BlankPlace(page: page, blank: $0.id))
    }
  }

  /// Whether the person still has to do something about it. As long as a question has no answer, each
  /// of its boxes waits.
  func waits(_ blank: FormBlank, at place: BlankPlace) -> Bool {
    guard !blank.isOptional, isEmpty(blank, at: place) else { return false }
    return blank.choice.map { !isAnswered($0, on: place.page) } ?? !isSomebodyElses(blank, at: place)
  }

  // MARK: Going from one to the next

  /// - Parameter isInView: True after a click on it. The paper stays where it is then.
  public func goToBlank(_ place: BlankPlace, isInView: Bool = false) {
    // Going through goes on from wherever the person goes.
    if let before = activeBlank, before != place { looked(at: before) }
    if typing != nil { endTyping(goesOn: goingThrough != nil) }
    letGo()
    // Nobody could see what is typed under all the pages.
    leaveGrid()
    // It may have been one that was added and left empty.
    guard let blank = blank(at: place) else {
      // There is no blank to go on in.
      if goingThrough != nil { desk?.endComingClose(.whereItWas) }
      (activeBlank, goingThrough) = (nil, nil)
      desk?.handChanged()
      return
    }
    activeBlank = place
    tookFillItself = false
    (arrivedAt, hasStrayLetters) = (.now, false)
    if let through = goingThrough { goingThrough = arriving(at: place, blank, through) }
    if blank.kind == .signature {
      // The other tools would draw or write on the line.
      if let tool, tool != .fill { self.tool = .sign }
    } else {
      tool = .fill
      if blank.kind != .tick {
        typing = Typing(
          target: .blank(place), page: place.page, mark: answer(in: place)?.id ?? UUID())
        typingPace.rest()
      }
    }
    desk?.handChanged()
    // Space ticks or signs now, wherever the keyboard was.
    desk?.takeKeyboard()
    if goingThrough != nil {
      showInHand(place)
      sayStop()
    } else if !isInView {
      desk?.reveal(place.page, blank.area, isGentle: true)
    }
  }

  /// Where the blanks after the one in hand begin, or else those from the page in view on.
  private func next(in all: [(place: BlankPlace, blank: FormBlank)]) -> Int {
    if let here = all.firstIndex(where: { $0.place == activeBlank }) { return here + 1 }
    let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
    return all.firstIndex { (packet.index(of: $0.place.page) ?? 0) >= page } ?? all.count
  }

  /// Tab: goes to what waits next, and after the last one to the first. Returns false if nothing
  /// else waits.
  @discardableResult
  public func goToNextWaiting() -> Bool {
    let all = allBlanks
    let next = next(in: all)
    let found = (all[next...] + all[..<next]).first {
      $0.place != activeBlank && waits($0.blank, at: $0.place)
    }
    if let found { goToBlank(found.place) }
    return found != nil
  }

  /// Return: goes to the next blank, also to one that is filled in. After the last one it goes to
  /// what still waits, and if nothing does, typing ends.
  public func goOn() {
    if goingThrough != nil, activeBlank != nil { return goOnThrough() }
    let all = allBlanks
    let next = next(in: all)
    if next < all.count { return goToBlank(all[next].place) }
    if goToNextWaiting() { return }
    // From the menu it can also be chosen at the end of the document, with no blank in hand.
    if activeBlank != nil { endTyping() } else if let first = all.first { goToBlank(first.place) }
  }

  /// Shift-Tab: goes back one blank, also to one that is filled in. Returns false if there is none
  /// before.
  @discardableResult
  public func goBack() -> Bool {
    if goingThrough != nil, activeBlank != nil {
      goBackThrough()
      return true
    }
    let all = allBlanks
    let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
    let here =
      all.firstIndex { $0.place == activeBlank }
      ?? all.firstIndex { (packet.index(of: $0.place.page) ?? 0) > page } ?? all.count
    guard here > 0 else { return false }
    goToBlank(all[here - 1].place)
    return true
  }

  // MARK: Filling them in

  /// Whether some words would all be on the page in place of the ones that are typed. Letters can
  /// always be taken away.
  func hasRoom(for text: String) -> Bool {
    guard let typing else { return true }
    func isRoom(_ text: String) -> Bool {
      switch typing.target {
      case .blank(let place): return hasRoom(for: text, in: place)
      case .text:
        guard let page = page(typing.page), let note = typedNote(saying: text) else { return true }
        return text.utf8.count <= Limits.textLength && note.fits(on: page.size)
      }
    }
    let before = typedText
    return isRoom(text) || text.utf16.count < before.utf16.count && !isRoom(before)
  }

  private func hasRoom(for value: String, in place: BlankPlace) -> Bool {
    guard let page = page(place.page), let blank = blank(at: place) else { return false }
    return engines.forms.placement(of: value, in: blank, on: page).remainder.isEmpty
  }

  /// Puts a value in a blank, as it was typed so far.
  func fill(_ place: BlankPlace, with value: String, during gesture: Packet.Gesture?) {
    guard let page = page(place.page), let blank = blank(at: place) else { return }
    let set = engines.forms.placement(of: value, in: blank, on: page)
    let area = set.area ?? blank.area
    let existing = answer(in: place)
    change { packet in
      guard let letters = set.place else {
        if let existing { packet.delete(marks: [existing.id], during: gesture) }
        return
      }
      if let existing {
        try packet.setAnswer(of: existing.id, to: value, at: letters, in: area, look: blank.look, during: gesture)
      } else {
        let answer = Answer(value, place: letters, area: area, blank: blank.id, look: blank.look)
        let id = typing?.target == .blank(place) ? typing?.mark : nil
        try packet.add(
          Mark(.answer(answer), id: id ?? UUID()), to: place.page, during: gesture)
      }
    }
  }

  /// Writes a whole value in a blank that nobody types in. Nothing of it may be cut off, so one that
  /// is too long is refused. Returns false then.
  @discardableResult
  func write(_ value: String, in place: BlankPlace) -> Bool {
    let value = blank(at: place)?.inItsLines(value) ?? value
    guard hasRoom(for: value, in: place) else {
      sayThereIsNoRoom(in: .blank(place))
      return false
    }
    typingPace.rest()
    fill(place, with: value, during: nil)
    desk?.typedTextChanged()
    return true
  }

  /// Says why letters were refused.
  func sayThereIsNoRoom(in target: Typing.Target) {
    let words = Words.current.typing
    say(target == .text ? words.noRoomOnPage : words.noRoomInBlank, id: Self.noRoom)
  }
  static let noRoom = "room"

  /// Ticks a box, or takes the tick away. Only one of several boxes that answer one question keeps
  /// its tick.
  public func toggleTick(_ place: BlankPlace) {
    guard let blank = blank(at: place), blank.kind == .tick else { return }
    let gesture = Packet.Gesture()
    if let mark = answer(in: place) {
      change { $0.delete(marks: [mark.id], during: gesture) }
    } else {
      if let choice = blank.choice {
        let others = blanks(on: place.page).filter { $0.choice?.id == choice.id }
          .compactMap { answer(in: BlankPlace(page: place.page, blank: $0.id))?.id }
        if !others.isEmpty { change { $0.delete(marks: others, during: gesture) } }
      }
      fill(place, with: "✓", during: gesture)
    }
    sayTick()
  }

  /// One of the person's details that would fit, or today's date, unless something else was typed.
  public func suggestion(for blank: FormBlank, at place: BlankPlace) -> String? {
    suggestion(for: blank, at: place, isInHand: activeBlank == place)
  }

  func suggestion(for blank: FormBlank, at place: BlankPlace, isInHand: Bool) -> String? {
    let value: String
    if let date = blank.date {
      // Beside a signature it is nearly always today. Any other date is offered today only once someone is at it.
      guard date.isPlain || isInHand, let today = today(in: blank, at: place) else { return nil }
      value = today
    } else {
      return suggestions(for: blank, at: place).first
    }
    let typed = answer(in: place)?.answer?.value ?? ""
    guard typed != value, value.lowercased().hasPrefix(typed.lowercased()), hasRoom(for: value, in: place)
    else { return nil }
    return value
  }

  /// All the saved details that would fit in a blank and go on with what is typed there.
  func suggestions(for blank: FormBlank, at place: BlankPlace) -> [String] {
    guard blank.date == nil, let kind = blank.detail else { return [] }
    let typed = answer(in: place)?.answer?.value ?? ""
    return person.values(for: kind).map(blank.inItsLines).filter {
      $0 != typed && $0.lowercased().hasPrefix(typed.lowercased()) && hasRoom(for: $0, in: place)
    }
  }

  /// What is typed in the blank in hand, if it could be saved for other forms and isn't yet.
  func savable(for blank: FormBlank, at place: BlankPlace) -> String? {
    guard activeBlank == place, let kind = blank.detail, kind != .cityAndPostcode,
      let typed = answer(in: place)?.answer?.value.trimmingCharacters(in: .whitespacesAndNewlines), typed.count > 1,
      !person.isSaved(typed, as: kind)
    else { return nil }
    return typed
  }

  func save(at place: BlankPlace) {
    guard let blank = blank(at: place), let kind = blank.detail, let value = savable(for: blank, at: place)
    else { return }
    let words = Words.current.margin
    if person.save(value, as: kind) {
      // Its note says so, in the line that asked.
      justKept = place
      unsay("saved")
    } else {
      say(words.savedIsFull(Person.mostOfAKind), kind: .problem, id: "saved", button: words.editDetails) {
        NSApplication.shared.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil)
      }
    }
    desk?.handChanged()
  }

  // MARK: What is proposed

  /// What is proposed for each blank that waits, in the order of reading. A value is proposed once in a document,
  /// unless two blanks are named alike, such as *Name* on each page. Rows of a table are never alike: only one of
  /// them can be the person's.
  ///
  /// - Parameter skipping: Those that were left as they are while going through. What was proposed there may be proposed
  ///   further on.
  func proposals(skipping decided: Set<BlankPlace> = []) -> [(place: BlankPlace, value: String)] {
    offered(skipping: decided).proposals
  }

  /// Whether two blanks ask for the same, so that the same may go in both: *Your name* and *Print name*, but not one
  /// row of a table and the next.
  func isAlike(_ one: FormBlank, at place: BlankPlace, _ other: FormBlank, at otherPlace: BlankPlace) -> Bool {
    guard one.detail == other.detail, Blank.Purpose.telling(one.name) == Blank.Purpose.telling(other.name) else {
      return false
    }
    return place.page != otherPlace.page || !Self.areRows(one.area, other.area)
  }

  /// Whether two blanks of a page are rows of one table: under each other, as wide, and near.
  nonisolated static func areRows(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) < 6 && abs(a.width - b.width) < 6 && abs(a.midY - b.midY) < 3.5 * max(a.height, b.height)
  }

  /// What is proposed for each blank that waits, apart from the dates beside lines that aren't signed yet: they come with
  /// the signature.
  var fillable: [(place: BlankPlace, value: String)] { offered(skipping: goingThrough?.decided ?? []).fillable }

  // MARK: What is offered

  /// Writes what is proposed in all the rest, one after another where one sees it, in one step for undo.
  public func useTheRest() {
    // Nothing is written that nobody was shown. In the blank in hand that is what stands pale there, and nothing else.
    let rest = fillable.filter { goingThrough == nil || $0.place != activeBlank || proposalInHand != nil }
    endTyping()
    guard !rest.isEmpty else { return }
    tool = .fill
    let gesture = Packet.Gesture()
    walk(rest.compactMap { step(filling: $0.place, with: $0.value, during: gesture) }) { [weak self] in
      self?.desk?.handChanged()
    }
  }

  func step(filling place: BlankPlace, with value: String, during gesture: Packet.Gesture) -> WalkStep? {
    guard let page = page(place.page), let blank = blank(at: place) else { return nil }
    let set = engines.forms.placement(of: value, in: blank, on: page)
    guard let letters = set.place else { return nil }
    let answer = Answer(value, place: letters, area: set.area ?? blank.area, blank: blank.id, look: blank.look)
    return WalkStep(page: place.page, mark: Mark(.answer(answer))) { [weak self] in
      self?.fill(place, with: value, during: gesture)
    }
  }

  /// Today's date with the name of the month if there is room for it, and shorter before its letters get smaller.
  func today(in blank: FormBlank, at place: BlankPlace) -> String? {
    guard let page = page(place.page) else { return nil }
    func size(_ text: String) -> CGFloat? {
      guard case .letters(_, let size, _) = engines.forms.placement(of: text, in: blank, on: page).place
      else { return nil }
      return size
    }
    let ways = TodaysDate.ways(toFill: blank)
    let natural = size("1")
    return ways.first { size($0) == natural && hasRoom(for: $0, in: place) } ?? ways.last
  }

  /// Fills in the suggested detail and goes to the next blank that waits.
  ///
  /// - Parameter chosen: One of the others that were offered.
  public func useSuggestion(at place: BlankPlace, _ chosen: String? = nil) {
    guard let blank = blank(at: place) else { return }
    if goingThrough != nil, place == activeBlank {
      // Only what stands pale there or in its note.
      let value = chosen ?? proposalInHand?.value ?? insteadInHand?.value
      return value.map { use($0, in: place) } ?? goOnThrough()
    }
    guard let value = chosen ?? suggestion(for: blank, at: place) else { return }
    if let kind = blank.detail, blank.date == nil { person.prefer(value, as: kind) }
    let wasActive = activeBlank == place
    if write(value, in: place), wasActive, !goToNextWaiting() { endTyping() }
  }

  // MARK: Blanks that aren't, and others that are

  /// Says that an empty blank isn't one. While going through, it goes on to the next if that was the one in hand.
  public func ignore(_ place: BlankPlace) {
    guard goingThrough != nil else { return ignore([place], takesAnswers: true) }
    let stop = stop(at: place)
    let isInHand = activeBlank.map { self.stop(at: $0) } == stop
    let last = isInHand ? closeStop(at: place) : nil
    take(BlankStep(ignoring: [place], takesAnswers: true, in: self))
    if isInHand { goToNextStop(after: stop, at: last) }
  }

  /// Says of several at once that nothing belongs there. All boxes of a question go together.
  ///
  /// - Parameter takesAnswers: Also takes away what is written there. Of several at once only the empty ones are meant.
  func ignore(_ places: [BlankPlace], takesAnswers: Bool = false) {
    endTyping()
    take(BlankStep(ignoring: places, takesAnswers: takesAnswers, in: self))
  }

  /// Does it, as one step for undo.
  private func take(_ step: BlankStep) {
    let places = step.places
    guard let first = places.first else { return }
    let page = places.allSatisfy { $0.page == first.page } ? first.page : nil
    let before = blank(at: first)
    count(step, isCounted: step.isCounted)
    let area = places.count == 1 ? (before ?? blank(at: first))?.area : nil
    var id: UUID?
    let gesture = Packet.Gesture()
    change { packet in
      id = packet.note(aside: step.isCounted ? "Put Back Blank" : "Not Needed", on: page, at: area, during: gesture)
      // What was written there goes with it, in the same step.
      if !step.answers.isEmpty { packet.delete(marks: step.answers, during: gesture) }
    }
    if let id { blankSteps[id] = step }
  }

  /// Undo or Redo has come to a step about blanks.
  func blankStep(_ id: UUID, isBack: Bool) {
    guard let step = blankSteps[id] else { return }
    count(step, isCounted: step.isCounted != isBack)
  }

  private func count(_ step: BlankStep, isCounted: Bool) {
    // While going through, the next one comes.
    if !isCounted, goingThrough == nil, let activeBlank, step.places.contains(activeBlank) { endTyping() }
    for place in step.found {
      if isCounted {
        blankChanges.ignored[place.page]?.remove(place.blank)
        if blankChanges.ignored[place.page]?.isEmpty == true { blankChanges.ignored[place.page] = nil }
      } else {
        blankChanges.ignored[place.page, default: []].insert(place.blank)
      }
    }
    for (page, blank) in step.own {
      blankChanges.added[page]?.removeAll { $0.id == blank.id }
      if isCounted { blankChanges.added[page, default: []].append(blank) }
      if blankChanges.added[page]?.isEmpty == true { blankChanges.added[page] = nil }
    }
    blanksChanged()
  }

  private func blanksChanged() {
    // Something else is left to do than when it was sent.
    sentAt = nil
    desk?.handChanged()
    keepSoon()
  }

  /// Makes a blank where someone clicked with Fill in and none was found. If someone said before that
  /// there is none, it is one again.
  public func addBlank(at point: CGPoint, on page: Page) {
    let ignored = blankChanges.ignored[page.id] ?? []
    if let blank = blanks[page.id]?.first(where: {
      ignored.contains($0.id) && $0.area.insetBy(dx: -2, dy: -2).contains(point)
    }) {
      let place = BlankPlace(page: page.id, blank: blank.id)
      take(BlankStep(isCounted: true, found: [place]))
      return goToBlank(place, isInView: true)
    }
    Task { [engines, weak self] in
      guard let found = try? await engines.forms.blank(at: point, on: page) else { return }
      self?.add(found, on: page)
    }
  }

  /// A blank someone added and then left empty is gone again. It can't be seen, so nobody could
  /// take it away.
  func forgetIfUnused(_ place: BlankPlace) {
    guard let index = blankChanges.added[place.page]?.firstIndex(where: { $0.id == place.blank }),
      answer(in: place) == nil,
      // What was undone may come back, and needs its blank.
      !packet.canRedo
    else { return }
    blankChanges.added[place.page]?.remove(at: index)
    // Whoever only clicked somewhere has done nothing.
    if blankChanges.added[place.page]?.isEmpty == true { blankChanges.added[place.page] = nil }
    keepSoon()
  }

  private func add(_ found: FormBlank, on page: Page) {
    var blank = found
    // Kept the way the file measures, so that it stays in its place when the page is turned.
    blank.area = blank.area.applying(page.fromFile.inverted())
    blankChanges.added[page.id, default: []].append(blank)
    keepSoon()
    goToBlank(BlankPlace(page: page.id, blank: blank.id), isInView: true)
  }
}

/// Saying of some blanks that nothing belongs there, or that something does after all.
struct BlankStep {
  var isCounted: Bool
  /// Those that were found on the pages.
  var found: [BlankPlace] = []
  /// Those that the person has made.
  var own: [(page: Page.ID, blank: FormBlank)] = []
  /// What is written in them, which is taken away.
  var answers: [Mark.ID] = []

  var places: [BlankPlace] { found + own.map { BlankPlace(page: $0.page, blank: $0.blank.id) } }
}

extension BlankStep {
  /// Nothing belongs in some blanks. All boxes of a question go together.
  @MainActor
  fileprivate init(ignoring places: [BlankPlace], takesAnswers: Bool = false, in model: DocumentModel) {
    self.init(isCounted: false)
    for place in places {
      guard let blank = model.blank(at: place) else { continue }
      let same = blank.choice.map { choice in
        model.blanks(on: place.page).filter { $0.choice?.id == choice.id }
          .map { BlankPlace(page: place.page, blank: $0.id) }
      }
      for place in same ?? [place] {
        // A signature or something drawn there has to be taken away by itself, because it is no answer.
        let answer = model.answer(in: place)
        guard let blank = model.blank(at: place), answer != nil || model.isEmpty(blank, at: place) else { continue }
        if takesAnswers, let answer { self.answers.append(answer.id) } else if answer != nil { continue }
        if let own = model.blankChanges.added[place.page]?.first(where: { $0.id == place.blank }) {
          self.own.append((place.page, own))
        } else {
          found.append(place)
        }
      }
    }
  }
}

extension FormBlank {
  /// A value as it can stand here. In one line there are no others, and what was copied from several
  /// goes on after a space.
  func inItsLines(_ text: String) -> String {
    func isBreak(_ letter: Character) -> Bool { letter.isNewline || letter == "\t" }
    guard kind != .block, text.contains(where: isBreak) else { return text }
    return text.split(whereSeparator: isBreak)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      .joined(separator: " ")
  }
}

extension Mark {
  /// Whether it is a signature or something written by hand that stands in an area for the most part.
  fileprivate func isDrawn(in area: CGRect) -> Bool {
    switch kind {
    case .signature, .pen: break
    default: return false
    }
    let part = frame.intersection(area)
    return !part.isNull && part.width * part.height > frame.width * frame.height * 0.5
  }
}

extension TextNote {
  /// Whether most of its letters stand in an area. People write on the line and a little across it.
  func stands(in area: CGRect) -> Bool {
    let area = area.insetBy(dx: -2, dy: -5)
    guard frame.intersects(area) else { return false }
    func size(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
    let lines = letterPlaces.areas(of: 0..<text.utf16.count)
    let inside = lines.reduce(0) { $0 + size($1.intersection(area)) }
    return inside > lines.reduce(0) { $0 + size($1) } / 2
  }
}
