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
    /// What a mark becomes. Nil means it is gone, and `index` is where it goes if it was.
    case mark(Mark.ID, on: Page.ID, Mark?, index: Int)
    case sheet(Page.ID, Sheet, original: Sheet?, marks: [Mark])
    case order([Page.ID])
    case held([Page.ID], Bool)
    case insert([Placed])
    case remove([Page.ID])

    /// What it decides completely. Of two edits about the same thing in one step, undoing needs
    /// only the older one.
    fileprivate var subject: AnyHashable? {
      switch self {
      case .mark(let id, _, _, _): id
      case .sheet(let id, _, _, _): ["sheet", id] as [AnyHashable]
      case .order: "order"
      case .held, .insert, .remove: nil
      }
    }
  }

  struct Placed: Sendable {
    let page: Page
    let index: Int
  }

  fileprivate struct Step: Sendable {
    let change: Packet.Change
    /// In the order they have to be carried out.
    var edits: [Edit]
    let gesture: Packet.Gesture?
    /// What marks were like when the gesture began to move or resize them.
    var starts: [Mark.ID: Mark] = [:]
  }

  private var done: [Step] = []
  private var undone: [Step] = []

  fileprivate var last: Packet.Change? { done.last?.change }
  fileprivate var next: Packet.Change? { undone.last?.change }
  fileprivate var count: Int { done.count }
  var editCounts: [Int] { done.map(\.edits.count) }

  /// What `mark` was when `gesture` took hold of it.
  func start(of mark: Mark, during gesture: Packet.Gesture?) -> Mark {
    guard let gesture, let step = done.last, step.gesture == gesture else { return mark }
    return step.starts[mark.id] ?? mark
  }

  /// `reverse` takes back what was just done, and `now` tells what a mark has become.
  mutating func record(
    _ change: Packet.Change, _ reverse: [Edit], during gesture: Packet.Gesture?,
    startingFrom start: Mark?,
    now: (Mark.ID, Page.ID) -> Mark?
  ) {
    undone = []
    var step = Step(change: change, edits: [], gesture: gesture)
    if let gesture, let last = done.last, last.gesture == gesture {
      step = last
      done.removeLast()
    } else if !done.isEmpty {
      done[done.count - 1].starts = [:]
    }
    if let start, step.starts[start.id] == nil { step.starts[start.id] = start }
    for edit in reverse {
      if let subject = edit.subject, step.edits.contains(where: { $0.subject == subject }) {
        continue
      }
      step.edits.insert(edit, at: 0)
    }
    // Something dragged back to where it was, or typed and deleted again, leaves nothing to undo.
    step.edits.removeAll { edit in
      if case .mark(let id, let page, let mark, _) = edit { now(id, page) == mark } else { false }
    }
    if !step.edits.isEmpty { done.append(step) }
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

  /// Takes back the last step and returns what it was, so the window can go there.
  @discardableResult
  public mutating func undo() -> Change? {
    guard let step = history.takeLast() else { return nil }
    history.pushUndone(reversed(step))
    return step.change
  }

  @discardableResult
  public mutating func redo() -> Change? {
    guard let step = history.takeNext() else { return nil }
    history.pushDone(reversed(step))
    return step.change
  }

  /// Takes back what was done with `gesture` as if it had never begun, for Escape during a drag.
  public mutating func cancel(_ gesture: Gesture) {
    guard history.isLast(gesture), let step = history.takeLast() else { return }
    _ = reversed(step)
  }

  /// Carries out a step and returns the one that does the opposite.
  private mutating func reversed(_ step: History.Step) -> History.Step {
    var reverse: [History.Edit] = []
    for edit in step.edits { reverse.insert(apply(edit), at: 0) }
    return History.Step(change: step.change, edits: reverse, gesture: nil)
  }
}
