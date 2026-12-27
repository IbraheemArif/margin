import SwiftUI

/// A note that is near enough to be made, with everything that decides how it looks. Where it lies isn't among it.
struct MadeNote: Identifiable, Equatable {
  let note: MarginNote
  let height: CGFloat
  var isActive = false
  var hasArrow = false
  var isChosen = false
  var isChoosing = false
  var isOnTheWay = false
  /// How much of it is seen where it goes under something, see `NoteLayout.share`.
  var share: CGFloat = 1
  /// When VoiceOver comes to it.
  var turn = 0.0

  var id: MarginNote.ID { note.id }
  /// The notes are made in groups, so that only the few that are in one with it are looked at again when a note comes, goes
  /// or changes. It stays in its group for as long as it is there, or it couldn't be seen moving. Which one doesn't matter.
  func group(of all: Int) -> Int { Int(UInt(bitPattern: id.hashValue) % UInt(all)) }

  static func == (a: MadeNote, b: MadeNote) -> Bool {
    a.note.looks(like: b.note) && a.height == b.height && a.isActive == b.isActive && a.hasArrow == b.hasArrow
      && a.isChosen == b.isChosen && a.isChoosing == b.isChoosing && a.isOnTheWay == b.isOnTheWay
      && a.share == b.share && a.turn == b.turn
  }
}

/// Some of the notes that are made. While the paper is scrolled or changes its size all of them lie elsewhere in every
/// picture, and nearly always that is all that is different. SwiftUI asks whether it is equal, and looks at nothing in it
/// then. It doesn't need `equatable()` for that, which would make one view of all of them, and `AtTheirHeights` has to lay
/// each by itself.
struct NoteRows<Row: View>: View, Equatable {
  let notes: [MadeNote]
  /// It goes by what the note says of itself. What else it takes along is only what a press leads to.
  @ViewBuilder let row: (MadeNote) -> Row
  @Themed private var theme

  init(_ notes: [MadeNote], @ViewBuilder row: @escaping (MadeNote) -> Row) { (self.notes, self.row) = (notes, row) }

  nonisolated static func == (a: NoteRows, b: NoteRows) -> Bool { MainActor.assumeIsolated { a.notes == b.notes } }

  var body: some View {
    ForEach(notes) { made in
      row(made)
        // On its way under the head. What is hardly seen any more can't be pressed either.
        .opacity(made.share)
        .allowsHitTesting(made.share >= 0.5)
        .accessibilitySortPriority(made.turn)
        // What is in it stays where it is in it. Without this each word would be told its new place.
        .geometryGroup()
        .layoutValue(key: AtTheirHeights.Name.self, value: made.id)
        .transition(NoteComesAndGoes(way: made.note.isOwn || theme.reducesMotion ? 0 : -18))
    }
  }
}

/// Arrives with a small movement, or only fades.
///
/// A note that goes is seen for a moment longer, and can lie over the one that has taken its place, because it is in another
/// group. Whoever presses there means the one that stays.
private struct NoteComesAndGoes: Transition {
  /// None with Reduce Motion.
  let way: CGFloat
  /// With Reduce Motion, SwiftUI puts a fade of its own in the place of every transition that doesn't say this, also of one
  /// that is combined with others. The note that has gone would take whatever is pressed there in the next second then.
  static let properties = TransitionProperties(hasMotion: false)

  func body(content: Content, phase: TransitionPhase) -> some View {
    content
      .opacity(phase.isIdentity ? 1 : 0)
      .offset(x: phase.isIdentity ? 0 : way)
      .allowsHitTesting(phase.isIdentity)
  }
}

/// Lays notes at their heights, whatever else there is.
struct AtTheirHeights: Layout {
  struct Name: LayoutValueKey { static let defaultValue: MarginNote.ID? = nil }

  let tops: [MarginNote.ID: CGFloat]

  /// Where each was laid last. One that goes is still seen for a moment, and goes where it was.
  func makeCache(subviews: Subviews) -> [MarginNote.ID: CGFloat] { tops }
  func updateCache(_ cache: inout [MarginNote.ID: CGFloat], subviews: Subviews) {}

  func sizeThatFits(
    proposal: ProposedViewSize, subviews: Subviews, cache: inout [MarginNote.ID: CGFloat]
  ) -> CGSize { proposal.replacingUnspecifiedDimensions() }

  /// It is laid at its corner, and has no line of its own that others go by. Asked for one, it would look for it in every
  /// note.
  func explicitAlignment(
    of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
    cache: inout [MarginNote.ID: CGFloat]
  ) -> CGFloat? { nil }
  func explicitAlignment(
    of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
    cache: inout [MarginNote.ID: CGFloat]
  ) -> CGFloat? { nil }
  func spacing(subviews: Subviews, cache: inout [MarginNote.ID: CGFloat]) -> ViewSpacing { .zero }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [MarginNote.ID: CGFloat]
  ) {
    var laid: [MarginNote.ID: CGFloat] = [:]
    laid.reserveCapacity(subviews.count)
    for row in subviews {
      guard let name = row[Name.self] else { continue }
      let top = tops[name] ?? cache[name] ?? 0
      laid[name] = top
      row.place(at: CGPoint(x: bounds.minX, y: bounds.minY + top), proposal: proposal)
    }
    cache = laid
  }
}
