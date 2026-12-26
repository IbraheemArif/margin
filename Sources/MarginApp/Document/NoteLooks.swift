import MarginUI

extension NoteFact {
  /// How it looks in the margin, wherever that is.
  var note: MarginNote {
    MarginNote(
      id: target.id, kind: kind, title: title, detail: detail, anchor: 0, others: others, isBehind: isBehind)
  }

  private var kind: MarginNote.Kind {
    switch target {
    case .mark, .chosenWords, .comment, .crooked: return own ?? .waiting
    case .held: return .heldDetail
    case .blank:
      if let stop { return .stop(stop) }
      if let suggestion { return isToday ? .today(TodaysDate.spoken()) : .suggestion(suggestion) }
      return isKept ? .kept : isSavable ? .savable : .waiting
    }
  }
}
