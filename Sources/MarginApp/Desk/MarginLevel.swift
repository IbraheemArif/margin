import CoreGraphics
import MarginCore
import MarginUI

// The notes in the margin, level with what they are about.

extension DeskController {
  /// Works out the notes again, level with what they are about.
  func updateMargin() {
    // It doesn't go while the view still flies back from the last place.
    model.followMargin(hasRoom: !layout.marginStands || closeUp != nil)
    // Nobody sees it then, and it is made again at the end.
    guard closeUp?.isReturning != false || layout.marginStands else { return }
    showNotes(model.notes)
    levelMargin()
    if let pointed = model.pointedNote, margin.targets[pointed.id] == nil { model.pointedNote = nil }
    let active = model.activeBlank.map { NoteTarget.blank($0).id }
    if margin.active != active { margin.active = active }
    let chosen = Set(model.chosenNotes.map { NoteTarget.blank($0).id }.filter { margin.targets[$0] != nil })
    if margin.chosen != chosen { margin.chosen = chosen }
    updateHead()
  }

  /// Nearly always they are the same, and the pages lie where they did. When only the pages lie elsewhere, the notes stay
  /// as they are and have other levels.
  private func showNotes(_ pages: [PageNotes]) {
    let isSame = levelNotes?.notes.elementsEqual(pages, by: ===) == true
    if isSame, levelNotes?.layout == layoutChange { return }
    let numbers = pages.map { layout.index(of: $0.page) }
    let levels = levels(of: pages, in: layout)
    if !isSame || levelNotes?.numbers != numbers {
      var notes: [MarginNote] = []
      notes.reserveCapacity(levels.count)
      for (page, number) in zip(pages, numbers) {
        let place = number.map { Words.current.pages.page($0 + 1).lowercased() }
        for note in page.shown {
          var note = note
          note.level = levels[notes.count]
          if let place { note.place = place }
          notes.append(note)
        }
      }
      margin.pages = pages
      if !margin.shown.elementsEqual(notes, by: { $0.looks(like: $1) }) { margin.shown = notes }
    }
    levelNotes = (pages, numbers, layoutChange)
    margin.atRest = levels
  }

  /// Where the notes are level on a desk that lies like this. It is asked for the desk as it is laid out and for every
  /// size on the way to another one, so that a note lies where it will stay when the paper comes to rest.
  private func levels(of pages: [PageNotes], in layout: DeskLayout) -> [NoteLevel] {
    var levels: [NoteLevel] = []
    levels.reserveCapacity(pages.reduce(0) { $0 + $1.facts.count })
    for page in pages {
      let index = layout.index(of: page.page)
      let (sheet, start) = (index.map { layout.sheets[$0] }, index.map(layout.least) ?? 0)
      for number in page.facts.indices {
        guard let sheet else {
          levels.append(NoteLevel(anchor: -layout.paperTop, reach: MarginNote.usualReach, start: start))
          continue
        }
        let area = page.facts[number].beside.area
        var level = NoteLevel(
          anchor: sheet.onDesk(CGPoint(x: 0, y: area.midY)).y, reach: sheet.onDesk(area).height / 2 + 6, start: start)
        if case .crooked = page.facts[number].target { level.stay(on: sheet.frame, under: layout.paperTop) }
        level.anchor -= layout.paperTop
        levels.append(level)
      }
    }
    return levels
  }

  /// Puts the notes level with what they are about as that is seen at this moment, also while the pages change their size.
  /// Nothing is told to the margin if they are there already, as they are when the desk is laid out where a hand led it.
  func levelMargin() {
    // The pages lie elsewhere by now, and the notes are put level with that in a moment.
    guard let levelNotes, levelNotes.layout == layoutChange else { return }
    var levels = margin.atRest
    if let lead {
      levels = self.levels(of: levelNotes.notes, in: lead.next)
    } else if flight?.isStep == true, case let behind = behind, behind != Behind() {
      let (larger, top) = (1 + behind.scale, layout.paperTop)
      func seen(_ height: CGFloat) -> CGFloat { larger * (height + top) + behind.shift.dy - top }
      levels = levels.map { level in
        NoteLevel(
          anchor: seen(level.anchor), reach: level.reach * larger, start: seen(level.start),
          stays: level.stays.map { seen($0.lowerBound)...seen($0.upperBound) })
      }
    }
    if margin.levels != levels { margin.levels = levels }
  }

  /// Whether the pages are on their way to another size, under a hand or as a step.
  var sizeChanges: Bool { lead != nil || flight?.isStep == true }

  /// The pointer is on a note, or on none any more.
  ///
  /// While the pages change their size the notes go by under a pointer that rests. For each of them everything on the
  /// paper would be looked at again, so only the last one is said, once the pages have come to rest.
  func point(to note: NoteTarget?) {
    guard sizeChanges else {
      pointedLater = nil
      return model.point(to: note)
    }
    pointedLater = .some(note)
  }

  /// Says what the pointer is on by now. Laying out the desk comes first.
  func sayPointed() {
    guard pointedLater != nil, !sizeChanges else { return }
    DispatchQueue.main.async { [weak self] in
      MainActor.assumeIsolated {
        guard let self, !self.sizeChanges, let note = self.pointedLater else { return }
        self.pointedLater = nil
        // It may have gone meanwhile.
        self.model.point(to: note.flatMap { self.margin.targets[$0.id] == nil ? nil : $0 })
      }
    }
  }

  /// The margin stands alone from the moment the paper has grown into its room. It takes that form under the hand that
  /// makes the paper grow, and doesn't wait for it to rest.
  func takeForm(in shown: DeskLayout) {
    var stands = shown.marginStands
    // Fingers that hover at that size would turn it over again and again, so it goes back a little later than it came.
    if !stands, place.marginStands, marginRoom > 0, case .fixed = rule {
      stands = shown.paperWidth + marginRoom > wholeRoom.width - Self.mostBetweenForms
    }
    guard place.marginStands != stands else { return }
    place.formIsSeen = sizeChanges
    place.marginStands = stands
  }

  private static let mostBetweenForms: CGFloat = 8

  func updateHead() {
    let head = model.head
    if margin.head != head { margin.head = head }
  }
}

extension NoteLevel {
  /// It is about all of its page, so it is there for as long as that is looked at.
  fileprivate mutating func stay(on page: CGRect, under paperTop: CGFloat) {
    stays = (page.minY - paperTop)...(page.maxY - paperTop)
    // From close by, the place that it stands beside can be further down than the window goes.
    anchor = min(anchor, page.minY + MarginNote.mostUnderTheTop)
  }
}

extension MarginNote {
  static let mostUnderTheTop: CGFloat = 60
}
