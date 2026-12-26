import CoreGraphics
import MarginCore
import MarginUI

// What stands on both sides of the paper, and whether it is shown: the pages at the left and the margin at the right.

/// When the margin stands beside the paper: when it has something to say. Beside a letter that is only read it is closed.
struct MarginRule: Equatable {
  /// What lies in it now. Any of these opens it by itself.
  enum Reason: CaseIterable {
    /// Something is left to fill in, or is being filled in.
    case form
    /// Every blank was gone through, and the margin says that all is done and what comes next.
    case done
    /// Fill in is in hand, and the margin says that nothing was found for it, or is still looked for.
    case noBlanks
    /// The person or somebody else wrote a note about a place on the pages. Highlights alone are no reason, or the
    /// paper would go aside under the hand that marks one after another.
    case notes
    /// A note is being written, or Note is in hand for the next one.
    case writing
    /// The contents, or the list of everything that was marked.
    case contents
    /// The places where a word stands.
    case finding
    /// Private details are looked for, or looked at.
    case hiding
    /// Page numbers or a watermark are chosen.
    case labels
    /// Something was blacked out because the app found it, and the margin says to read the pages again.
    case hidden
    /// What another version says, beside each place.
    case comparing
    /// A scan is crooked, and nothing else says that it can be straightened.
    case crooked
  }

  /// Whether someone opened or closed it. That counts for more than any reason.
  private(set) var choice: Bool?
  /// It opened for a form, and stays when that is filled in, so that nothing jumps with the last blank.
  private(set) var stays = false

  func isOpen(for reasons: Set<Reason>) -> Bool { choice ?? (stays || !reasons.isEmpty) }

  /// - Parameter hasRoom: It lies beside the paper. Where it takes room from the paper it isn't there for nothing.
  mutating func follow(_ reasons: Set<Reason>, hasRoom: Bool) {
    if reasons.contains(.form) { stays = true } else if !hasRoom { stays = false }
  }

  mutating func choose(_ isOpen: Bool) { choice = isOpen }

  /// Someone asks for something that lies in it. Whoever had closed it needs it again.
  mutating func ask() { if choice == false { choice = nil } }
}

extension DocumentModel {
  /// Whether the margin stands beside the paper.
  public var marginIsOpen: Bool { marginRule.isOpen(for: marginReasons) }

  private var marginReasons: Set<MarginRule.Reason> {
    var reasons: Set<MarginRule.Reason> = []
    if hasSomethingToFill { reasons.insert(.form) }
    if hasGoneThrough, known.signs.hasBlanks { reasons.insert(.done) }
    if tool == .fill, !hasBlanks { reasons.insert(.noBlanks) }
    if known.signs.hasRemarks || known.signs.hasComments { reasons.insert(.notes) }
    if remark != nil || tool == .note { reasons.insert(.writing) }
    if indexTab != nil { reasons.insert(.contents) }
    // Whoever closed the list only wants the arrows in the bar.
    if find.isOpen, !find.text.isEmpty, !foundListIsClosed { reasons.insert(.finding) }
    if hiding != nil { reasons.insert(.hiding) }
    if labels != nil { reasons.insert(.labels) }
    if hasFoundDetails { reasons.insert(.hidden) }
    if !differences.isEmpty { reasons.insert(.comparing) }
    if known.signs.isCrooked { reasons.insert(.crooked) }
    return reasons
  }

  /// Something waits in a blank, or the blank in hand does. Until everything that is done at once has been seen, nothing
  /// is over either.
  private var hasSomethingToFill: Bool {
    if activeBlank != nil || isWalking { return true }
    guard known.signs.isUnfilled else { return false }
    // Where nobody is named at a line, everything is the person's. Otherwise it has to be asked with every blank.
    return !known.signs.namesSigners || waitingCount > 0
  }

  /// - Parameter hasRoom: The margin lies beside the paper, and takes nothing from it that is wanted now.
  func followMargin(hasRoom: Bool) {
    var rule = marginRule
    rule.follow(marginReasons, hasRoom: hasRoom)
    if rule != marginRule { marginRule = rule }
  }

  /// Whether the pages are seen at the left. Where there is no room for both, the saved things take their place.
  var pagesAreSeen: Bool { pagesAreOpen && (leftHasRoom || !yoursIsOpen) }

  func switchPages() {
    pagesAreOpen = !pagesAreSeen
    if pagesAreOpen, !leftHasRoom { yoursIsOpen = false }
    Settled.pagesAreOpen = pagesAreOpen
  }

  func switchYours() { yoursIsOpen.toggle() }

  /// Opens or closes the margin. What was opened in it goes with it, so that it can be asked for again.
  func switchMargin() {
    let isOpen = !marginIsOpen
    if !isOpen {
      endRemark()
      if shownIndex != nil { openIndex(nil) }
      takeLabels()
    }
    marginRule.choose(isOpen)
  }
}
