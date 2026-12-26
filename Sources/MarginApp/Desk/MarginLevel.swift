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
    let notes = model.notes
    // On the way to another size the notes hold still, and are level again when the paper lands. If they are other
    // notes meanwhile, because something was filled in or a page went, they are shown at once and go along instead.
    var holds = false
    if flight?.isStep == true {
      if let levelNotes, levelNotes.notes.elementsEqual(notes, by: ===) {
        holds = true
      } else {
        flight?.isStep = false
        releaseMargin()
      }
    }
    if !holds { showNotes(notes) }
    if let pointed = model.pointedNote, margin.targets[pointed.id] == nil { model.pointedNote = nil }
    let active = model.activeBlank.map { NoteTarget.blank($0).id }
    if margin.active != active { margin.active = active }
    let chosen = Set(model.chosenNotes.map { NoteTarget.blank($0).id }.filter { margin.targets[$0] != nil })
    if margin.chosen != chosen { margin.chosen = chosen }
    updateHead()
  }

  /// Nearly always they are the same, and the pages lie where they did.
  private func showNotes(_ pages: [PageNotes]) {
    if let levelNotes, levelNotes.layout == layoutChange, levelNotes.notes.elementsEqual(pages, by: ===) { return }
    levelNotes = (pages, layoutChange)
    var notes: [MarginNote] = []
    notes.reserveCapacity(pages.reduce(0) { $0 + $1.facts.count })
    for page in pages {
      let index = layout.index(of: page.page)
      let sheet = index.map { (layout.sheets[$0], Words.current.pages.page($0 + 1).lowercased()) }
      let start = index.map(layout.least) ?? 0
      for (fact, note) in zip(page.facts, page.shown) {
        var note = note
        if let (sheet, place) = sheet {
          note.anchor = sheet.onDesk(CGPoint(x: 0, y: fact.beside.area.midY)).y
          note.reach = sheet.onDesk(fact.beside.area).height / 2 + 6
          note.place = place
          if case .crooked = fact.target { note.stay(on: sheet.frame, under: layout.paperTop) }
        }
        note.anchor -= layout.paperTop
        note.start = start
        notes.append(note)
      }
    }
    margin.pages = pages
    if margin.notes != notes { margin.notes = notes }
  }

  /// The column holds still while the size changes, and is paler meanwhile, because only the note beside the hand is
  /// level then. No arrow points from it, as from close by.
  func holdMargin() {
    if !margin.isHeld { margin.isHeld = true }
    if margin.isLevel { margin.isLevel = false }
  }

  /// The notes are level with what they are about again, and come back to their full strength.
  func releaseMargin() {
    if margin.isHeld { margin.isHeld = false }
    if margin.isLevel != (closeUp == nil) { margin.isLevel = closeUp == nil }
  }

  /// The paper rests at its size after a step: the notes are put where they are level.
  func settleMargin() {
    levelNotes = nil
    updateMargin()
    updatePlace()
    releaseMargin()
  }

  func updateHead() {
    let head = model.head
    if margin.head != head { margin.head = head }
  }
}

extension MarginNote {
  /// It is about all of its page, so it is there for as long as that is looked at.
  fileprivate mutating func stay(on page: CGRect, under paperTop: CGFloat) {
    stays = (page.minY - paperTop)...(page.maxY - paperTop)
    // From close by, the place that it stands beside can be further down than the window goes.
    anchor = min(anchor, page.minY + Self.mostUnderTheTop)
  }

  static let mostUnderTheTop: CGFloat = 60
}
