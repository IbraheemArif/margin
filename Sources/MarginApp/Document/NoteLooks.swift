import MarginUI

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
