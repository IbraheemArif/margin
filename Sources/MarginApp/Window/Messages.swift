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
  /// first, and then the newest. Only why something can't be done stays in front of what is asked or offered afterwards,
  /// until somebody has read and closed it.
  private(set) var all: [Notice] = []
  /// What waits for as long as something lies over the page that has to be answered first. It is said, and only not seen.
  var waiting: String?
  var shown: Notice? { all.first { $0.id != waiting } }
  /// The store doesn't open, for as long as that is so and also once the message about it was closed. The empty window
  /// says it where the work would be, and not over it.
  var store: Notice? { didSet { storeIsTried = false } }
  /// Somebody has pressed its button there, and nothing has come of it yet.
  private(set) var storeIsTried = false
  var shownBesideStore: Notice? { all.first { ![waiting, Notice.store].contains($0.id) } }
  @ObservationIgnored private var count = 0

  /// Something about the same takes the place of what was said about it before, without coming in anew.
  func say(_ notice: Notice) {
    if notice.id == Notice.store { store = notice }
    var notice = notice
    count += 1
    notice.order = count
    if let index = all.firstIndex(where: { $0.id == notice.id }) {
      let before = all.remove(at: index)
      (notice.message.times, notice.order) = (before.message.times + 1, before.order)
      // What somebody is about to answer doesn't move.
      if before.weight == notice.weight, !notice.isPassing { return all.insert(notice, at: index) }
    }
    if notice.isPassing {
      guard !all.contains(where: \.isOpen) else { return }
    }
    all.removeAll(where: \.isPassing)
    let place = all.firstIndex {
      $0.weight < notice.weight || $0.weight == notice.weight && (notice.saysWhyNot || !$0.saysWhyNot)
    }
    all.insert(notice, at: place ?? all.count)
    // Two things to decide are enough for anybody. The oldest of those that matter least goes. Only what is in danger is
    // never left out, and what is new goes last.
    while all.count(where: \.isOpen) > 2 {
      let others = all.filter { $0.isOpen && !$0.isDanger }
      let known = others.filter { $0.id != notice.id }
      guard let least = known.min(by: { ($0.weight, $0.order) < ($1.weight, $1.order) }) ?? others.last else { break }
      unsay(least.id)
    }
  }

  func unsay(_ id: String) {
    all.removeAll { $0.id == id }
    if id == Notice.store, store != nil { store = nil }
  }
  func unsay(where isOver: (Notice) -> Bool) { all.removeAll(where: isOver) }
  func isSaid(_ id: String) -> Bool { all.contains { $0.id == id } }

  /// Says the same in other words. Returns false if it isn't said any more.
  func resay(_ id: String, _ title: String, _ detail: String?, button: String?, progress: Double? = nil) -> Bool {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return false }
    var message = all[index].message
    (message.title, message.detail, message.action, message.progress) = (title, detail, button, progress)
    all[index].message = message
    return true
  }

  /// Something else is done on the document, so nobody needs to be told any longer what happened before.
  func goOn() { if all.contains(where: \.isPassing) { all.removeAll(where: \.isPassing) } }

  /// It was closed or called off, or one of its buttons was pressed.
  func end(_ id: String, _ answer: MarginMessage.Answer?) {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return }
    let ended = all.remove(at: index)
    if let answer { ended.onAnswer(answer) } else { ended.onClose() }
  }

  /// The button in the empty window.
  func answerStore() {
    guard let store, !storeIsTried else { return }
    all.removeAll { $0.id == Notice.store }
    storeIsTried = true
    store.onAnswer(.action)
  }

  /// The same as `end` for the one that is seen.
  func endShown(_ answer: MarginMessage.Answer?) { if let shown { end(shown.id, answer) } }
}

extension Notice {
  var id: String { message.id }
  /// It only tells something, and goes by itself.
  var isPassing: Bool { message.kind == .notice }
  /// It stays until somebody does something about it.
  fileprivate var isOpen: Bool { message.kind == .problem || message.kind == .question }

  /// Something can't be done, and there is nothing to answer.
  fileprivate var saysWhyNot: Bool { message.kind == .problem && message.action == nil }

  fileprivate var weight: Int {
    switch message.kind {
    case .lasting: 0
    case .notice: 1
    case .problem, .question: (isDanger ? 4 : 2) + (isOfDocument ? 1 : 0)
    }
  }
}
