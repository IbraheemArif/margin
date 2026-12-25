import CoreGraphics
import MarginCore
import MarginUI

// The notes in the margin, level with what they are about.

extension DeskController {
  /// Works out the notes again, level with what they are about.
  func updateMargin() {
    // On the way the notes aren't made again for every picture.
    guard layoutFlight == nil else { return }
    // It doesn't go while the view still flies back from the last place.
    model.followMargin(hasRoom: !layout.marginStands || closeUp != nil)
    // Nobody sees it then, and it is made again at the end.
    guard closeUp?.isReturning != false || layout.marginStands else { return }
    showNotes(model.notes)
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
      let sheet = layout.index(of: page.page).map { (layout.sheets[$0], Words.current.pages.page($0 + 1).lowercased()) }
      for (fact, note) in zip(page.facts, page.shown) {
        var note = note
        if let (sheet, place) = sheet {
          note.anchor = sheet.onDesk(CGPoint(x: 0, y: fact.beside.area.midY)).y
          note.place = place
          if case .crooked = fact.target { note.stay(on: sheet.frame, under: layout.paperTop) }
        }
        note.anchor -= layout.paperTop
        notes.append(note)
      }
    }
    margin.pages = pages
    if margin.notes != notes { margin.notes = notes }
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

extension NoteFact {
  /// How it looks in the margin, wherever that is.
  var note: MarginNote {
    let kind: MarginNote.Kind =
      switch target {
      case .mark, .chosenWords, .comment, .crooked: own ?? .waiting
      case .blank:
        suggestion.map { value in
          progress.map { .proposal(value, $0) } ?? (isToday ? .today(TodaysDate.spoken()) : .suggestion(value))
        } ?? (isSavable ? .savable : .waiting)
      case .held: .heldDetail
      }
    return MarginNote(id: target.id, kind: kind, title: title, detail: detail, anchor: 0, others: others)
  }
}
