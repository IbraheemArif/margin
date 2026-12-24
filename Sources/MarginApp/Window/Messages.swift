import MarginUI
import Observation

/// Everything that is said in a window, of which one thing is seen at a time.
///
/// What only tells something is never kept for later: the next thing takes its place, it goes with the next thing that is
/// done, and while something is open it isn't said at all. What went wrong or needs a decision stays until it is closed or
/// answered, or until its reason is gone.
@MainActor
@Observable
final class Messages {
  /// What is seen comes first: what puts a copy or saved work in danger, then whatever else is open, then what only
  /// tells something, and then what is still going on. Of those that matter as much, what is about the document comes
  /// first, and then the newest.
  private(set) var all: [Notice] = []
  /// What waits for as long as something lies over the page that has to be answered first. It is said, and only not seen.
  var waiting: String?
  var shown: Notice? { all.first { $0.id != waiting } }

  /// Something about the same takes the place of what was said about it before, without coming in anew.
  func say(_ notice: Notice) {
    var notice = notice
    if let index = all.firstIndex(where: { $0.id == notice.id }) {
      let before = all.remove(at: index)
      notice.message.times = before.message.times + 1
      // What somebody is about to answer doesn't move.
      if before.weight == notice.weight, !notice.isPassing { return all.insert(notice, at: index) }
    }
    if notice.isPassing {
      guard !all.contains(where: \.isOpen) else { return }
    }
    all.removeAll(where: \.isPassing)
    all.insert(notice, at: all.firstIndex { $0.weight <= notice.weight } ?? all.count)
    // Two things to decide are enough for anybody. Only what is in danger is never left out, and what is new goes last.
    while all.count(where: \.isOpen) > 2 {
      let others = all.filter { $0.isOpen && !$0.isDanger }
      guard let least = others.last(where: { $0.id != notice.id }) ?? others.last else { break }
      unsay(least.id)
    }
  }

  func unsay(_ id: String) { all.removeAll { $0.id == id } }
  func unsay(where isOver: (Notice) -> Bool) { all.removeAll(where: isOver) }
  func isSaid(_ id: String) -> Bool { all.contains { $0.id == id } }

  /// Says the same in other words. Returns false if it isn't said any more.
  func resay(_ id: String, _ title: String, _ detail: String?, button: String?) -> Bool {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return false }
    var message = all[index].message
    (message.title, message.detail, message.action) = (title, detail, button)
    all[index].message = message
    return true
  }

  /// Something else is done on the document, so nobody needs to be told any longer what happened before.
  func goOn() { if all.contains(where: \.isPassing) { all.removeAll(where: \.isPassing) } }

  /// It was closed, or one of its buttons was pressed.
  func end(_ id: String, _ answer: MarginMessage.Answer?) {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return }
    let ended = all.remove(at: index)
    if let answer { ended.onAnswer(answer) } else { ended.onClose() }
  }

  /// The same for the one that is seen.
  func endShown(_ answer: MarginMessage.Answer?) { if let shown { end(shown.id, answer) } }
}

extension Notice {
  var id: String { message.id }
  /// It only tells something, and goes by itself.
  var isPassing: Bool { message.kind == .notice }
  /// It stays until somebody does something about it.
  fileprivate var isOpen: Bool { message.kind == .problem || message.kind == .question }

  fileprivate var weight: Int {
    switch message.kind {
    case .lasting: 0
    case .notice: 1
    case .problem, .question: (isDanger ? 4 : 2) + (isOfDocument ? 1 : 0)
    }
  }
}
