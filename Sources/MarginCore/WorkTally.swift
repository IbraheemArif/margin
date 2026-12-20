import Foundation

/// How much was done to a document, for saying it in a line without showing any of it.
public struct WorkTally: Equatable, Sendable {
  public var answers = 0
  public var signatures = 0
  /// Also what is black on a part that was cut off, or on a page that isn't in the copy.
  public var blackouts = 0
  /// Everything else that was put on the pages.
  public var others = 0
  /// Pages that stay here.
  public var heldPages = 0

  public init() {}

  public init(_ work: SavedWork) {
    for page in work.pages where page.isGone != true {
      if page.isHeld { heldPages += 1 }
      blackouts += (page.cutOff ?? []).count { $0.mark.isBlackout }
      for mark in page.marks {
        switch mark.kind {
        case .answer: answers += 1
        case .signature: signatures += 1
        case .blackout where mark.isBlackout: blackouts += 1
        default: others += 1
        }
      }
    }
  }
}
