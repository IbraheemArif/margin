import Foundation
import MarginCore
import MarginUI
import PrivateStore

// Going back to the original: the opened file as it is, or what a document joined from several files was right after
// joining. Nothing outside the document changes: kept details, signatures, the folder, the settings and every file stay.

extension DocumentModel {
  /// What *Revert to Original* goes back to.
  var original: Packet { beginning ?? file.packet }

  /// Whether anything was done that going back would take away.
  public var canRevert: Bool { !packet.isLike(original) || blankChanges != WorkState.Blanks() }

  /// What goes, in a few words, for the sheet that asks first.
  var revertWords: Words.Saying {
    let departures = packet.departures(from: original)
    var gone = Words.Gone(
      answers: departures.made.answers, signatures: departures.made.signatures,
      blackouts: departures.made.blackouts, others: departures.made.others, heldPages: departures.made.heldPages)
    gone.added = departures.added.map { ($0.name.map { URL(filePath: $0).title }, $0.count) }
    gone.isRearranged = departures.isRearranged
    (gone.numbers, gone.watermark) = (departures.labels.numbers != nil, departures.labels.watermark != nil)
    gone.blanks = blankChanges != WorkState.Blanks()
    gone.isJoined = beginning != nil
    let words = Words.current.reverting
    return Words.Saying(words.question, words.goes(gone))
  }

  func askToRevert() {
    // The sheet says how much goes.
    finishLargeStep()
    takeLabels()
    guard canRevert, sheet == nil, !isReverting else { return }
    endTyping()
    sheet = .revert
  }

  /// The person read what goes, and agreed. What is here now is kept apart first, as earlier work of its own, so that it
  /// is there also after the window was closed. If that can't be done, nothing changes.
  func revert() {
    closeSheet()
    finishLargeStep()
    guard canRevert, !isReverting else { return }
    isReverting = true
    Task {
      defer { isReverting = false }
      let kept: EarlierStep?
      do { kept = try await keepApart() } catch {
        let words = Words.current.reverting
        return say(words.notReverted, Notice.reason(for: error), kind: .problem, id: Self.revertID)
      }
      putOriginal(keeping: kept)
    }
  }

  private static let revertID = "revert"

  private func putOriginal(keeping kept: EarlierStep?) {
    // Undo may have come first. What was kept apart is all here, then.
    guard canRevert, !isClosed else {
      if let kept { Task { [engines] in try? await engines.keeper.work.forget([kept.document]) } }
      return
    }
    hurry()
    endTyping()
    endCropping()
    endHiding()
    takeLabels()
    leaveGrid()
    let step = Reverted(blanks: blankChanges, kept: kept, continued: (continued, continuedAt))
    let id = UUID()
    blankChanges = WorkState.Blanks()
    let original = original
    guard change(moves: true, { $0.revert(to: original, aside: id) }) else { return }
    reverts[id] = step
    unsay(Self.revertID)
    lookForEarlier()
  }

  /// Keeps what was done until now as other work on the same file, and says which. Nil if nothing was kept of it yet.
  private func keepApart() async throws -> EarlierStep? {
    try await finishAndSettle()
    guard let own = saver.document else { return nil }
    let work = engines.keeper.work
    let copy = try await work.begin(file.opened, copying: own)
    do {
      guard let state = copy.restored else { throw Problem.savedWorkDamaged }
      copy.update(state)
      try await copy.close()
      return EarlierStep(document: copy.document, changedAt: state.glance.changedAt)
    } catch {
      await copy.abandon()
      try? await work.forget([copy.document])
      throw error
    }
  }

  /// Undo or Redo has come to a step that may be a revert.
  func revertStep(_ id: UUID, isBack: Bool) {
    guard let step = reverts[id] else { return }
    if isBack {
      blankChanges = step.blanks
      // Everything of the work that was kept apart is here again, and nobody needs to be offered both.
      if let kept = step.kept { (continued, continuedAt) = (kept.document, kept.changedAt) }
    } else {
      blankChanges = WorkState.Blanks()
      (continued, continuedAt) = step.continued
    }
    desk?.handChanged()
    keepSoon()
    Task {
      try? await finishAndSettle()
      lookForEarlier()
    }
  }
}

/// What a revert changed that isn't on the pages.
struct Reverted {
  /// What the person had said about blanks.
  var blanks: WorkState.Blanks
  /// The work before it, kept apart.
  var kept: EarlierStep?
  /// What the work said it took everything from, before Undo said that it was the work kept apart.
  var continued: (DocumentID?, Date?)
}

/// Work that was kept apart, and when it was last changed.
struct EarlierStep {
  var document: DocumentID
  var changedAt: Date?
}
