import CoreGraphics

/// Decides where the notes in the margin go. It knows nothing about views or scrolling: positions are from the top of
/// the document, so scrolling can't change them.
public enum NoteLayout {
  /// From the foot of the head to where the notes are whole.
  static let underHead: CGFloat = 8

  public struct Item<ID: Hashable & Sendable>: Equatable, Sendable {
    public var id: ID
    /// The middle of the thing on the page that the note is about.
    public var anchor: CGFloat
    public var height: CGFloat
    /// How far the document is scrolled at least while that thing is in view.
    public var start: CGFloat

    public init(id: ID, anchor: CGFloat, height: CGFloat, start: CGFloat = 0) {
      self.id = id
      self.anchor = anchor
      self.height = height
      self.start = start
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
    ///
    /// - Parameter reach: Half the height of that and a little more.
    func isLevel(with anchor: CGFloat, within reach: CGFloat = 36) -> Bool { abs(middle - anchor) <= reach }
  }

  /// Puts every note level with its anchor, or as near as the others allow.
  ///
  /// Notes keep the order of their anchors, and notes with the same anchor keep the order they were given in. When two
  /// want the same place the later one moves down. The active note stays level, and those before it move up instead.
  /// Only when there is no room left above it does the active note move, and then no further than it must.
  ///
  /// - Parameters:
  ///   - top: The highest place a note may take, from the start of what is in view with it.
  ///   - step: Every place is a whole number of these. With that of a pixel the words stay sharp, and beside paper that
  ///     changes its size no note is ever more than half a pixel behind.
  public static func places<ID: Hashable & Sendable>(
    for items: [Item<ID>], active: ID?, spacing: CGFloat = Measure.noteSpacing, top: CGFloat = 0, step: CGFloat = 1
  ) -> [Place<ID>] {
    let sorted = items.enumerated()
      .sorted { ($0.element.anchor, $0.offset) < ($1.element.anchor, $1.offset) }
      .map(\.element)
    var places = sorted.map {
      Place(id: $0.id, top: (($0.anchor - $0.height / 2) / step).rounded() * step, height: $0.height)
    }

    func pushDown(_ range: Range<Int>) {
      for index in range {
        let above = index == 0 ? -CGFloat.infinity : places[index - 1].bottom + spacing
        places[index].top = max(places[index].top, sorted[index].start + top, above)
      }
    }

    guard let activeIndex = sorted.firstIndex(where: { $0.id == active }) else {
      pushDown(0..<places.count)
      return places
    }
    places[activeIndex].top = max(places[activeIndex].top, sorted[activeIndex].start + top)
    pushDown(0..<activeIndex)
    for index in (0..<activeIndex).reversed() {
      places[index].top = min(places[index].top, places[index + 1].top - spacing - places[index].height)
    }
    // Puts back what was moved above the top, and then everything after the active note.
    pushDown(0..<places.count)
    return places
  }

  /// A note that stays in view for as long as its page does, like the heading of a list.
  struct Staying<ID: Hashable & Sendable>: Equatable, Sendable {
    /// Where it goes among the others.
    var place: Place<ID>
    /// The furthest down that its top is taken along.
    var last: CGFloat
  }

  /// - Parameters:
  ///   - notes: From the highest to the lowest, each with where its page goes from and to.
  ///   - highest: The highest place a note may have before anybody scrolls, which is where these are held then.
  static func staying<ID: Hashable & Sendable>(
    _ notes: [(place: Place<ID>, page: ClosedRange<CGFloat>)], under highest: CGFloat,
    spacing: CGFloat = Measure.noteSpacing
  ) -> [Staying<ID>] {
    var above = -CGFloat.infinity
    return notes.map { place, page in
      // The next one pushes it on, and never lies on it.
      let last = max(place.top, end(of: page, height: place.height, under: highest) - place.height, above + spacing)
      above = last + place.height
      return Staying(place: place, last: last)
    }
  }

  /// How far down a note is taken along with its page: to the foot of that. The head can be higher than what is left of a
  /// small page, and then it goes on until the upper half of the page is out of view.
  static func end(of page: ClosedRange<CGFloat>, height: CGFloat, under highest: CGFloat) -> CGFloat {
    max(page.upperBound, (page.lowerBound + page.upperBound) / 2 + highest + height)
  }

  /// Where those that stay are now, and how many have gone under the head before them.
  ///
  /// - Parameters:
  ///   - edge: The highest place a note may have now, from the top of the document.
  ///   - bottom: Nobody asks for those that begin below that.
  static func held<ID: Hashable & Sendable>(
    _ notes: [Staying<ID>], under edge: CGFloat, to bottom: CGFloat, spacing: CGFloat = Measure.noteSpacing
  ) -> Held<ID> {
    // As in `first(of:where:)`: with every step of scrolling only those near the window are looked at.
    let start = first(of: notes) { $0.last + $0.place.height > edge - underHead }
    var held = Held<ID>(gone: start)
    var above = start > 0 ? notes[start - 1].last + notes[start - 1].place.height : -CGFloat.infinity
    for note in notes[start...] {
      var place = note.place
      place.top = max(place.top, min(edge, note.last), above + spacing)
      if place.top > bottom { break }
      above = place.bottom
      if place != note.place { held.foot = place.bottom }
      held.places.append(place)
    }
    return held
  }

  struct Held<ID: Hashable & Sendable>: Equatable, Sendable {
    /// How many are further up.
    var gone: Int
    var places: [Place<ID>] = []
    /// Where the lowest one ends that isn't in its own place. Other notes go under them there, as under the head.
    var foot: CGFloat?
  }

  /// How much of a note is seen where it goes under an edge, from 0 to 1. Words that are cut in half can't be read and only
  /// look like a mistake, so a note goes as a whole, within a few points. One that is higher than a few lines first goes
  /// under it line by line, or nobody could read its end.
  static func share<ID>(of place: Place<ID>, under edge: CGFloat) -> CGFloat {
    let over = edge - place.top - max(place.height - whole, 0)
    return 1 - min(max(over / fade, 0), 1)
  }

  /// A row of the margin, and what is taller than that.
  private static let whole: CGFloat = 60
  private static let fade: CGFloat = 12

  /// The notes that can't be seen, nearest first. At the top a note counts as seen while more than half is left of it, see
  /// `share`, and at the foot while its middle is.
  ///
  /// - Parameter places: From the highest to the lowest, as `places` gives them.
  public static func hidden<ID: Hashable & Sendable>(
    _ places: [Place<ID>], visible: ClosedRange<CGFloat>
  ) -> (above: ReversedCollection<ArraySlice<Place<ID>>>, below: ArraySlice<Place<ID>>) {
    let start = first(of: places) { share(of: $0, under: visible.lowerBound) >= 0.5 }
    let end = max(start, first(of: places) { $0.middle > visible.upperBound })
    return (places[..<start].reversed(), places[end...])
  }

  /// The ones with their middle between two heights.
  static func seen<ID>(_ places: [Place<ID>], from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    let start = first(of: places) { $0.middle >= top }
    return start..<max(start, first(of: places) { $0.middle > bottom })
  }

  /// It is asked with every step of scrolling, and there can be thousands, so half of them are ruled out with each look.
  private static func first<Note>(of places: [Note], where isPast: (Note) -> Bool) -> Int {
    var (low, high) = (0, places.count)
    while low < high {
      let middle = (low + high) / 2
      if isPast(places[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }
}
