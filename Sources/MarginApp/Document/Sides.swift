import CoreGraphics
import MarginCore
import MarginUI

// What stands on both sides of the paper, and whether it is shown: the pages at the left and the margin at the right.

/// When the margin stands beside the paper: when it has something to say. Beside a letter that is only read it is closed.
struct MarginRule: Equatable {
  /// What lies in it now. Any of these opens it by itself.
  enum Reason: CaseIterable {
    /// There are blanks, or Fill in is in hand to make some.
    case form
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
    /// Something was blacked out because the app found it, and the margin says to read the pages again.
    case hidden
    /// What another version says, beside each place.
    case comparing
    /// A scan lies crooked, and nothing else says that it can be straightened.
    case crooked
  }

  /// Whether someone opened or closed it. That counts for more than any reason.
  private(set) var choice: Bool?

  func isOpen(for reasons: Set<Reason>) -> Bool { choice ?? !reasons.isEmpty }

  mutating func choose(_ isOpen: Bool) { choice = isOpen }

  /// Someone asks for something that lies in it. Whoever had closed it needs it again.
  mutating func ask() { if choice == false { choice = nil } }
}

extension DocumentModel {
  /// Whether the margin stands beside the paper.
  public var marginIsOpen: Bool { marginRule.isOpen(for: marginReasons) }

  private var marginReasons: Set<MarginRule.Reason> {
    var reasons: Set<MarginRule.Reason> = []
    if tool == .fill || hasBlanks { reasons.insert(.form) }
    if packet.pages.contains(where: { $0.marks.contains { $0.remark != nil } }) || !commentFacts.isEmpty {
      reasons.insert(.notes)
    }
    if remark != nil || tool == .note { reasons.insert(.writing) }
    if indexTab != nil { reasons.insert(.contents) }
    // Whoever closed the list only wants the arrows in the bar.
    if find.isOpen, !find.text.isEmpty, !foundListIsClosed { reasons.insert(.finding) }
    if hiding != nil { reasons.insert(.hiding) }
    if hasFoundDetails { reasons.insert(.hidden) }
    if !differences.isEmpty { reasons.insert(.comparing) }
    if !crookedFacts.isEmpty { reasons.insert(.crooked) }
    return reasons
  }

  func switchPages() {
    pagesAreOpen.toggle()
    Settled.pagesAreOpen = pagesAreOpen
  }

  func switchYours() { yoursIsOpen.toggle() }

  /// Opens or closes the margin. What was opened in it goes with it, so that it can be asked for again.
  func switchMargin() {
    let isOpen = !marginIsOpen
    if !isOpen {
      endRemark()
      if shownIndex != nil { openIndex(nil) }
    }
    marginRule.choose(isOpen)
  }
}
