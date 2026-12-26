import CoreGraphics
import Foundation

extension Packet {
  /// Something that was done, for the menu and for going to where it happened.
  public struct Change: Equatable, Sendable {
    /// Short, for *Undo Draw Circle*.
    public let name: String
    /// Nil if it was about several pages.
    public let page: Page.ID?
    /// Where on that page, if it was about one mark.
    public let area: CGRect?
    /// Set if it was about something that isn't on the pages themselves, see `Packet.note(aside:)`.
    public var aside: UUID?
  }

  /// Makes one step of undo out of everything done with it: a drag, a line of typing, or covering the
  /// same number in five places. Make one when it begins, pass it with each change, and forget it.
  public struct Gesture: Hashable, Sendable {
    private let id = UUID()
    public init() {}
  }
}

/// What was done and how to take it back.
///
/// A step holds only what it changed and not the whole packet, so it costs as much as the marks in
/// it and there is no need for a limit.
struct History: Sendable {
  /// One change to the list of pages. Carrying it out gives the one that takes it back.
  enum Edit: Sendable {
    /// What a mark becomes. Nil means it is gone, and `index` is where it goes if it was, among every mark of the page.
    case mark(Mark.ID, on: Page.ID, Mark?, index: Int)
    /// `marks` are all of them, with the ones that are cut off.
    case sheet(Page.ID, Sheet, original: Sheet?, marks: [Mark])
    case order([Page.ID])
    case held([Page.ID], Bool)
    case gone([Page.ID], Bool)
    case insert([Placed])
    case remove([Page.ID])
    /// The page numbers and the watermark.
    case labels(PageLabels)
    /// Something that only the one who did it knows about.
    case aside

    /// What it decides completely. Of two edits about the same thing in one step, undoing needs
    /// only the older one.
    fileprivate var isAboutAMark: Bool { if case .mark = self { true } else { false } }

    /// The same without some marks, or nil if it was about one of them.
    fileprivate func without(_ gone: Set<Mark.ID>) -> Edit? {
      switch self {
      case .mark(let id, _, _, _): gone.contains(id) ? nil : self
      case .sheet(let id, let sheet, let original, let marks):
        .sheet(id, sheet, original: original, marks: marks.filter { !gone.contains($0.id) })
      default: self
      }
    }

    fileprivate var subject: Subject? {
      switch self {
      case .mark(let id, let page, _, _): .mark(id, on: page)
      case .sheet(let id, _, _, _): .sheet(id)
      case .order: .order
      case .labels: .labels
      case .held, .gone, .insert, .remove, .aside: nil
      }
    }
  }

  fileprivate enum Subject: Hashable {
    /// With its page, because it may go from one to another.
    case mark(Mark.ID, on: Page.ID)
    case sheet(Page.ID)
    case order
    case labels
  }

  struct Placed: Sendable {
    let page: Page
    let index: Int
  }

  fileprivate struct Step: Sendable {
    let change: Packet.Change
    /// The newest last, the other way round from how they are carried out. A step can hold thousands, such as for
    /// blacking out everything that was found, and putting each in front of all the others took minutes.
    private var newestLast: [Edit]
    /// What they are about.
    private var subjects: Set<Subject>
    let gesture: Packet.Gesture?
    /// What marks were like when the gesture began to move or resize them.
    var starts: [Mark.ID: Mark] = [:]

    /// - Parameter edits: In the order they have to be carried out.
    init(change: Packet.Change, edits: [Edit], gesture: Packet.Gesture?) {
      self.change = change
      newestLast = edits.reversed()
      subjects = Set(edits.compactMap(\.subject))
      self.gesture = gesture
    }

    /// In the order they have to be carried out.
    var edits: ReversedCollection<[Edit]> { newestLast.reversed() }
    var count: Int { newestLast.count }

    func isAbout(_ subject: Subject) -> Bool { subjects.contains(subject) }

    /// Of two edits about the same thing, undoing needs only the older one. Returns false if that is here already.
    mutating func add(_ edit: Edit) -> Bool {
      if let subject = edit.subject, !subjects.insert(subject).inserted { return false }
      newestLast.append(edit)
      return true
    }

    /// Leaves out the edits about marks that are as they were before the step, among those from `start` on and those
    /// about `again`. Without them, among all.
    mutating func dropUnchanged(
      from start: Int? = nil, about again: Set<Subject> = [], _ now: (Mark.ID, Page.ID) -> Mark?
    ) {
      func isUnchanged(_ edit: Edit) -> Bool {
        if case .mark(let id, let page, let mark, _) = edit { now(id, page) == mark } else { false }
      }
      var candidates = Array(newestLast.indices)
      if let start {
        candidates = Array(start..<newestLast.count)
        if !again.isEmpty {
          candidates += newestLast.indices.prefix(start).filter { newestLast[$0].subject.map(again.contains) == true }
        }
      }
      let drop = IndexSet(candidates.filter { isUnchanged(newestLast[$0]) })
      guard !drop.isEmpty else { return }
      for index in drop.reversed() {
        if let subject = newestLast.remove(at: index).subject { subjects.remove(subject) }
      }
    }

    /// The same without what it did to some marks, or nil if nothing is left.
    func without(_ gone: Set<Mark.ID>) -> Step? {
      var step = self
      step.newestLast = newestLast.compactMap { $0.without(gone) }
      guard !step.newestLast.isEmpty else { return nil }
      if step.count < count { step.subjects = Set(step.newestLast.compactMap(\.subject)) }
      return step
    }

    /// Whether it changes one of these marks itself, and not only a page that they are on.
    func changes(_ marks: Set<Mark.ID>) -> Bool {
      newestLast.contains { if case .mark(let id, _, _, _) = $0 { marks.contains(id) } else { false } }
    }

    /// Whether carrying it out needs them on the page or puts them there.
    func holds(_ marks: Set<Mark.ID>) -> Bool {
      newestLast.contains { edit in
        switch edit {
        case .mark(let id, _, _, _): marks.contains(id)
        case .sheet(_, _, _, let all): all.contains { marks.contains($0.id) }
        default: false
        }
      }
    }

    /// The same with some marks that are put there first. Of two edits about the same mark its own one stays.
    func beginning(with marks: [Edit]) -> Step {
      let new = marks.filter { edit in edit.subject.map { !isAbout($0) } ?? true }
      return Step(change: change, edits: new + edits, gesture: gesture)
    }

    /// The change, with the place where its marks are once the edits are carried out.
    var place: Packet.Change {
      var found: (page: Page.ID, area: CGRect)?
      for case .mark(_, let page, let mark?, _) in edits where page == found?.page ?? page {
        found = (page, mark.frame.union(found?.area ?? .null))
      }
      guard let found else { return change }
      return Packet.Change(name: change.name, page: found.page, area: found.area, aside: change.aside)
    }
  }

  private var done: [Step] = []
  private var undone: [Step] = []
  /// What could be done again before the last step began, for when that comes to nothing.
  private var dropped: [Step] = []

  fileprivate var last: Packet.Change? { done.last?.change }
  fileprivate var next: Packet.Change? { undone.last?.change }
  fileprivate var count: Int { done.count }
  fileprivate var lastSize: Int { done.last?.count ?? 0 }
  fileprivate var nextSize: Int { undone.last?.count ?? 0 }
  var editCounts: [Int] { done.map(\.edits.count) }

  /// What `mark` was when `gesture` took hold of it.
  func start(of mark: Mark, during gesture: Packet.Gesture?) -> Mark {
    guard let gesture, let step = done.last, step.gesture == gesture else { return mark }
    return step.starts[mark.id] ?? mark
  }

  /// Where a mark lay among the others on a page when `gesture` took it away from there.
  func index(of mark: Mark.ID, on page: Page.ID, during gesture: Packet.Gesture?) -> Int? {
    guard let gesture, let step = done.last, step.gesture == gesture, step.isAbout(.mark(mark, on: page)) else {
      return nil
    }
    for case .mark(mark, page, .some, let index) in step.edits { return index }
    return nil
  }

  /// `reverse` takes back what was just done, and `now` tells what a mark has become.
  mutating func record(
    _ change: Packet.Change, _ reverse: [Edit], during gesture: Packet.Gesture?,
    startingFrom start: Mark?,
    now: (Mark.ID, Page.ID) -> Mark?
  ) {
    if gesture == nil || done.last?.gesture != gesture {
      dropped = undone
      if !done.isEmpty { done[done.count - 1].starts = [:] }
      done.append(Step(change: change, edits: [], gesture: gesture))
    }
    undone = []
    // Changed where it is. A step can hold thousands of edits, and one more must not copy the others.
    let last = done.count - 1
    if let start, done[last].starts[start.id] == nil { done[last].starts[start.id] = start }
    let first = done[last].count
    var again: Set<Subject> = []
    for edit in reverse where !done[last].add(edit) {
      if let subject = edit.subject { again.insert(subject) }
    }
    // Something dragged back to where it was, or typed and deleted again, leaves nothing to undo. If only marks changed
    // now, only they can have come back.
    if reverse.allSatisfy(\.isAboutAMark) {
      done[last].dropUnchanged(from: first, about: again, now)
    } else {
      done[last].dropUnchanged(now)
    }
    if done[last].count == 0 {
      done.removeLast()
      undone = dropped
    }
  }

  /// Takes some marks out of every step, as if they had never been there. Only what can be done again with them stays, and
  /// is one step with putting them there.
  ///
  /// - Parameter now: What puts them there as they were just now.
  mutating func forget(_ gone: Set<Mark.ID>, asTheyWere now: [Edit]) {
    done = done.compactMap { $0.without(gone) }
    dropped = dropped.compactMap { $0.without(gone) }
    if undone.contains(where: { $0.changes(gone) }), let next = undone.lastIndex(where: { $0.holds(gone) }) {
      undone[next] = undone[next].beginning(with: now)
    } else {
      undone = undone.compactMap { $0.without(gone) }
    }
  }

  /// Takes out the last step as if it had never begun.
  fileprivate mutating func callOff() -> Step? {
    undone = dropped
    return done.popLast()
  }

  fileprivate mutating func takeLast() -> Step? { done.popLast() }
  fileprivate mutating func takeNext() -> Step? { undone.popLast() }
  fileprivate mutating func pushUndone(_ step: Step) { undone.append(step) }
  fileprivate mutating func pushDone(_ step: Step) { done.append(step) }
  fileprivate func isLast(_ gesture: Packet.Gesture) -> Bool { done.last?.gesture == gesture }
}

extension Packet {
  public var canUndo: Bool { history.last != nil }
  public var canRedo: Bool { history.next != nil }
  /// What `undo` would take back, for the menu: *Undo Draw Circle*.
  public var undoName: String? { history.last?.name }
  public var redoName: String? { history.next?.name }

  /// The page that was about, if it was one, and how many changes it was. There can be thousands in one step.
  public var undoPage: Page.ID? { history.last?.page }
  public var redoPage: Page.ID? { history.next?.page }
  public var undoSize: Int { history.lastSize }
  public var redoSize: Int { history.nextSize }
  /// How many steps `undo` could take back. Right after something was done it says which step that was.
  public var stepCount: Int { history.count }

  /// Makes one step of undo of something that isn't on the pages, such as that a blank isn't one. Nothing here changes.
  /// Whoever did it takes it back when `undo` returns this id, and does it again when `redo` does.
  ///
  /// - Parameter gesture: What is done with it on the pages belongs to the same step, if this comes first.
  public mutating func note(
    aside name: String, on page: Page.ID?, at area: CGRect? = nil, during gesture: Gesture? = nil
  ) -> UUID {
    let id = UUID()
    let change = Change(name: name, page: page, area: area, aside: id)
    history.record(change, [.aside], during: gesture, startingFrom: nil) { _, _ in nil }
    return id
  }

  /// Whether something was done with `gesture`, and nothing since.
  public func goesOn(_ gesture: Gesture) -> Bool { history.isLast(gesture) }

  /// Takes back the last step and returns what it was, so the window can go there.
  @discardableResult
  public mutating func undo() -> Change? {
    guard let step = history.takeLast() else { return nil }
    history.pushUndone(reversed(step))
    return step.place
  }

  @discardableResult
  public mutating func redo() -> Change? {
    guard let step = history.takeNext() else { return nil }
    history.pushDone(reversed(step))
    return step.place
  }

  /// Takes back what was done with `gesture` as if it had never begun, for Escape during a drag. What
  /// could be done again before still can.
  public mutating func cancel(_ gesture: Gesture) {
    guard history.isLast(gesture), let step = history.callOff() else { return }
    _ = reversed(step)
  }

  /// Carries out a step and returns the one that does the opposite.
  private mutating func reversed(_ step: History.Step) -> History.Step {
    let reverse = apply(step.edits)
    return History.Step(change: step.change, edits: reverse.reversed(), gesture: nil)
  }
}
