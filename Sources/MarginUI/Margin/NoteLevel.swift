import CoreGraphics

/// Where that which a note is about is seen, from the top of the first page. While the pages change their size it is
/// somewhere else in every picture, and what the note says stays the same.
public struct NoteLevel: Equatable, Sendable {
  /// All of them as `MarginNote` has them.
  public var anchor: CGFloat
  public var reach: CGFloat
  public var start: CGFloat
  public var stays: ClosedRange<CGFloat>?

  public init(anchor: CGFloat, reach: CGFloat, start: CGFloat = 0, stays: ClosedRange<CGFloat>? = nil) {
    (self.anchor, self.reach, self.start, self.stays) = (anchor, reach, start, stays)
  }
}

extension MarginNote {
  public var level: NoteLevel {
    get { NoteLevel(anchor: anchor, reach: reach, start: start, stays: stays) }
    set { (anchor, reach, start, stays) = (newValue.anchor, newValue.reach, newValue.start, newValue.stays) }
  }

  /// Whether it looks the same, wherever it lies.
  public func looks(like other: MarginNote) -> Bool {
    var other = other
    other.level = level
    return self == other
  }
}
