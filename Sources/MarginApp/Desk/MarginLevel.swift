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
    var targets: [MarginNote.ID: NoteTarget] = [:]
    let notes = model.noteFacts.map { fact -> MarginNote in
      let id = fact.target.id
      targets[id] = fact.target
      var anchor = CGFloat.zero
      var place: String?
      switch fact.beside {
      case .area(let area, let page):
        if let index = layout.index(of: page) {
          anchor = layout.sheets[index].onDesk(CGPoint(x: 0, y: area.midY)).y
          place = Words.current.pages.page(index + 1).lowercased()
        }
      }
      let kind: MarginNote.Kind =
        switch fact.target {
        case .mark, .chosenWords, .comment, .crooked: fact.own ?? .waiting
        case .blank:
          fact.suggestion.map { value in
            fact.progress.map { .proposal(value, $0) }
              ?? (fact.isToday ? .today(TodaysDate.spoken()) : .suggestion(value))
          } ?? (fact.isSavable ? .savable : .waiting)
        case .held: .heldDetail
        }
      return MarginNote(
        id: id, kind: kind, title: fact.title, detail: fact.detail,
        anchor: anchor - layout.paperTop, place: place, others: fact.others)
    }
    margin.targets = targets
    if let pointed = model.pointedNote, targets[pointed.id] == nil { model.pointedNote = nil }
    if margin.notes != notes { margin.notes = notes }
    let active = model.activeBlank.map { NoteTarget.blank($0).id }
    if margin.active != active { margin.active = active }
    let chosen = Set(model.chosenNotes.map { NoteTarget.blank($0).id }).intersection(targets.keys)
    if margin.chosen != chosen { margin.chosen = chosen }
    updateHead()
  }

  func updateHead() {
    let head = model.head
    if margin.head != head { margin.head = head }
  }
}
