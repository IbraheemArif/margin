import CoreGraphics

/// Decides where the notes in the margin go. It knows nothing about views or scrolling: positions are from the top of
/// the document, so scrolling can't change them.
public enum NoteLayout {
  public struct Item<ID: Hashable & Sendable>: Equatable, Sendable {
    public var id: ID
    /// The middle of the thing on the page that the note is about.
    public var anchor: CGFloat
    public var height: CGFloat

    public init(id: ID, anchor: CGFloat, height: CGFloat) {
      self.id = id
      self.anchor = anchor
      self.height = height
    }
  }

  public struct Place<ID: Hashable & Sendable>: Equatable, Sendable {
    public var id: ID
    public var top: CGFloat
    public var height: CGFloat

    public var bottom: CGFloat { top + height }
    public var middle: CGFloat { top + height / 2 }

    /// Whether it lies near enough to what it is about for an arrow to lead there. Further away it would point at
    /// something else.
    func isLevel(with anchor: CGFloat) -> Bool { abs(middle - anchor) <= 36 }
  }

  /// Puts every note level with its anchor, or as near as the others allow.
  ///
  /// Notes keep the order of their anchors, and notes with the same anchor keep the order they were given in. When two
  /// want the same place the later one moves down. The active note stays level, and those before it move up instead.
  /// Only when there is no room left above it does the active note move, and then no further than it must.
  ///
  /// - Parameter top: The highest place a note may take.
  public static func places<ID: Hashable & Sendable>(
    for items: [Item<ID>], active: ID?, spacing: CGFloat = Measure.noteSpacing, top: CGFloat = 0
  ) -> [Place<ID>] {
    let sorted = items.enumerated()
      .sorted { ($0.element.anchor, $0.offset) < ($1.element.anchor, $1.offset) }
      .map(\.element)
    // Whole points, so words stay sharp.
    var places = sorted.map { Place(id: $0.id, top: ($0.anchor - $0.height / 2).rounded(), height: $0.height) }

    func pushDown(_ range: Range<Int>) {
      for index in range {
        let highest = index == 0 ? top : places[index - 1].bottom + spacing
        places[index].top = max(places[index].top, highest)
      }
    }

    guard let activeIndex = sorted.firstIndex(where: { $0.id == active }) else {
      pushDown(0..<places.count)
      return places
    }
    places[activeIndex].top = max(places[activeIndex].top, top)
    pushDown(0..<activeIndex)
    for index in (0..<activeIndex).reversed() {
      places[index].top = min(places[index].top, places[index + 1].top - spacing - places[index].height)
    }
    // Puts back what was moved above the top, and then everything after the active note.
    pushDown(0..<places.count)
    return places
  }

  /// The notes that can't be seen, nearest first. A note counts as seen while its middle is.
  ///
  /// - Parameter places: From the highest to the lowest, as `places` gives them.
  public static func hidden<ID: Hashable & Sendable>(
    _ places: [Place<ID>], visible: ClosedRange<CGFloat>
  ) -> (above: ReversedCollection<ArraySlice<Place<ID>>>, below: ArraySlice<Place<ID>>) {
    let seen = seen(places, from: visible.lowerBound, to: visible.upperBound)
    return (places[..<seen.lowerBound].reversed(), places[seen.upperBound...])
  }

  /// The ones with their middle between two heights. It is asked with every step of scrolling, and there can be
  /// thousands, so half of them are ruled out with each look.
  static func seen<ID>(_ places: [Place<ID>], from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    func first(where isPast: (CGFloat) -> Bool) -> Int {
      var (low, high) = (0, places.count)
      while low < high {
        let middle = (low + high) / 2
        if isPast(places[middle].middle) { high = middle } else { low = middle + 1 }
      }
      return low
    }
    let start = first { $0 >= top }
    return start..<max(start, first { $0 > bottom })
  }
}
