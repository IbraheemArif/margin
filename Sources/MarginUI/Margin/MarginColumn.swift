import SwiftUI

/// What someone can do with their own marks and remarks.
public struct RemarkActions {
  /// The bare margin was pressed, this far down the document.
  var onGround: (CGFloat) -> Void
  var onWrite: (MarginNote.ID) -> Void
  var onType: (String) -> Void
  var onDone: () -> Void
  var onDelete: (MarginNote.ID) -> Void
  var onHighlight: () -> Void
  /// Changes the words themselves.
  var onEdit: () -> Void

  public init(
    onGround: @escaping (CGFloat) -> Void = { _ in }, onWrite: @escaping (MarginNote.ID) -> Void = { _ in },
    onType: @escaping (String) -> Void = { _ in }, onDone: @escaping () -> Void = {},
    onDelete: @escaping (MarginNote.ID) -> Void = { _ in }, onHighlight: @escaping () -> Void = {},
    onEdit: @escaping () -> Void = {}
  ) {
    self.onEdit = onEdit
    self.onGround = onGround
    self.onWrite = onWrite
    self.onType = onType
    self.onDone = onDone
    self.onDelete = onDelete
    self.onHighlight = onHighlight
  }
}

/// What lies on the margin: the head that says how things stand, the notes, and the count of those out of view. It
/// belongs in a `MarginSheet`.
public struct MarginColumn: View {
  private let head: MarginHead
  private let notes: [MarginNote]
  private let active: MarginNote.ID?
  private let scroll: CGFloat
  private let isLevel: Bool
  private let onGo: (MarginNote.ID) -> Void
  private let onUse: (MarginNote.ID) -> Void
  private let onPutBack: (MarginNote.ID) -> Void
  private let onChoose: (MarginNote.ID, String) -> Void
  private let onEditDetails: () -> Void
  private let onIgnore: (MarginNote.ID) -> Void
  private let onLeaveEmpty: (MarginNote.ID) -> Void
  private let onPoint: (MarginNote.ID?) -> Void
  private let chosen: Set<MarginNote.ID>
  private let onChooseNote: (MarginNote.ID, _ isRange: Bool) -> Void
  private let remarks: RemarkActions
  private let onHead: () -> Void
  private let onOffer: (MarginHead.Offer.ID) -> Void

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
  @State private var measure = NoteMeasure()
  /// A note that is dealt with makes room for the next one, with its button under the pointer.
  @State private var press = DoublePress()

  /// - Parameters:
  ///   - active: The note for the blank being filled.
  ///   - scroll: How far the document is scrolled: the point of the document at the top of this view, which is where the
  ///     first page begins before anybody scrolls. It is followed exactly and never animated.
  ///   - isLevel: False while the paper is seen from close by. No arrow would point at its place then.
  ///   - chosen: The notes that are chosen to do something with all of them.
  ///   - onChooseNote: One was chosen or let go of. With a range, everything from the last one to it is meant.
  ///   - onPoint: The pointer is on this note, so the app can show the place on the page. Nil when it leaves.
  public init(
    head: MarginHead, notes: [MarginNote], active: MarginNote.ID? = nil, scroll: CGFloat = 0,
    isLevel: Bool = true, chosen: Set<MarginNote.ID> = [],
    onGo: @escaping (MarginNote.ID) -> Void, onUse: @escaping (MarginNote.ID) -> Void,
    onPutBack: @escaping (MarginNote.ID) -> Void,
    onChoose: @escaping (MarginNote.ID, String) -> Void = { _, _ in }, onEditDetails: @escaping () -> Void = {},
    onIgnore: @escaping (MarginNote.ID) -> Void = { _ in },
    onLeaveEmpty: @escaping (MarginNote.ID) -> Void = { _ in },
    onChooseNote: @escaping (MarginNote.ID, _ isRange: Bool) -> Void = { _, _ in },
    onPoint: @escaping (MarginNote.ID?) -> Void = { _ in }, remarks: RemarkActions = RemarkActions(),
    onHead: @escaping () -> Void = {}, onOffer: @escaping (MarginHead.Offer.ID) -> Void = { _ in }
  ) {
    self.chosen = chosen
    self.onChooseNote = onChooseNote
    self.onOffer = onOffer
    self.onHead = onHead
    self.remarks = remarks
    self.head = head
    self.notes = notes
    self.active = active
    self.scroll = scroll
    self.isLevel = isLevel
    self.onGo = onGo
    self.onUse = onUse
    self.onPutBack = onPutBack
    self.onChoose = onChoose
    self.onEditDetails = onEditDetails
    self.onIgnore = onIgnore
    self.onLeaveEmpty = onLeaveEmpty
    self.onPoint = onPoint
  }

  private var width: CGFloat { marginWidth ?? Measure.margin }

  public var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let highest = Self.highest(under: head, theme, width)
      let placed = measure.placed(notes, active: active, scale: theme.textScale, width: width, under: highest)
      let free = max(size.height, 1)
      let hidden = hidden(placed.places, height: free)

      ZStack(alignment: .topLeading) {
        Color.clear
          .contentShape(Rectangle())
          // Nothing lies there, so it is a place to write.
          .onTapGesture(coordinateSpace: .local) { remarks.onGround(max($0.y, firstPlaceToWrite) + scroll) }
          .accessibilityHidden(true)
        visibleNotes(placed, highest, height: free)
          .mask(alignment: .topLeading) {
            NotesWindow(
              head: headHeight, foot: hidden.above.isEmpty && hidden.below.isEmpty ? 0 : footHeight,
              isSoft: !theme.reducesTransparency
            )
            .frame(width: width + Measure.arrowReach, height: free)
            .offset(x: -Measure.arrowReach)
          }
        // What it offers can be pressed down to where the first note may lie.
        HeadView(head: head, onOpen: onHead, onOffer: onOffer)
          .frame(height: headHeight + NotesWindow.softness)
        FootView(
          above: hidden.above.count, below: hidden.below.count, next: next(hidden),
          onAbove: { if let first = hidden.above.first { act(onGo, notes[first.id].id) } },
          onBelow: { if let first = hidden.below.first { act(onGo, notes[first.id].id) } },
          onPutBack: { act(onPutBack, $0) }, onUse: { act(onUse, $0) }
        )
        .frame(height: footHeight)
        .frame(height: free, alignment: .bottom)
      }
      .frame(width: width, height: size.height, alignment: .topLeading)
      .offset(x: Measure.arrowReach)
    }
    .frame(width: width + Measure.arrowReach)
  }

  // MARK: Notes

  /// Does what was pressed. The second press of a double click was for the note that was there first.
  private func act(_ work: (MarginNote.ID) -> Void, _ id: MarginNote.ID) {
    if !press.isLeftOver(on: id) { work(id) }
  }

  /// What decides whether notes move by spring. The anchors are left out: while the page is zoomed they change with
  /// every frame, and the notes must follow at once.
  private struct Arrangement: Equatable {
    var notes: [MarginNote.ID]
    var active: MarginNote.ID?
    /// Where they may begin, which changes with what the head offers.
    var highest: CGFloat
  }

  private struct NearNote: Identifiable {
    let note: MarginNote
    let place: NoteLayout.Place<Int>
    var id: MarginNote.ID { note.id }
  }

  private func visibleNotes(_ placed: NoteMeasure.Placed, _ highest: CGFloat, height: CGFloat) -> some View {
    // A long form has hundreds of notes. Only those near the window are made, and the one in hand.
    let seen = NoteLayout.seen(placed.places, from: scroll - 400, to: scroll + height + 400)
    var near = placed.places[seen].map { NearNote(note: notes[$0.id], place: $0) }
    if let active = placed.active, !near.contains(where: { $0.place.id == active }),
      let index = placed.places.firstIndex(where: { $0.id == active })
    {
      near.insert(
        NearNote(note: notes[active], place: placed.places[index]), at: index < seen.lowerBound ? 0 : near.count)
    }
    // The arrow leads to what is being filled in, or to what comes next.
    let next = active ?? placed.waiting
    let edge = scroll + headHeight
    return ZStack(alignment: .topLeading) {
      ForEach(near) { item in
        let (note, place) = (item.note, item.place)
        if note.isOwn {
          RemarkRow(
            note: note, isActive: note.id == active, height: place.height, onGo: { act(onGo, note.id) },
            onWrite: { remarks.onWrite(note.id) }, onType: { remarks.onType($0) }, onDone: remarks.onDone,
            onDelete: { act(remarks.onDelete, note.id) }, onHighlight: remarks.onHighlight, onEdit: remarks.onEdit,
            onPoint: { onPoint($0 ? note.id : nil) }
          )
          .equatable()
          .goesUnder(NoteLayout.share(of: place, under: edge))
          .offset(y: place.top)
          .transition(.opacity)
        } else {
          NoteRow(
            note: note, isActive: note.id == active, height: place.height,
            hasArrow: isLevel && note.id == next && place.isLevel(with: note.anchor),
            isChosen: chosen.contains(note.id), isChoosing: !chosen.isEmpty,
            onGo: { act(onGo, note.id) },
            onButton: { act(note.isHeld ? onPutBack : onUse, note.id) },
            onChoose: { onChoose(note.id, $0) }, onEditDetails: onEditDetails,
            onIgnore: { act(onIgnore, note.id) }, onLeave: { act(onLeaveEmpty, note.id) },
            onChooseNote: { onChooseNote(note.id, $0) },
            onPoint: { onPoint($0 ? note.id : nil) }
          )
          .equatable()
          .goesUnder(NoteLayout.share(of: place, under: edge))
          .offset(y: place.top)
          .transition(theme.arrival(x: -18))
        }
      }
    }
    .frame(width: width, height: height, alignment: .topLeading)
    .animation(
      theme.movement(.note), value: Arrangement(notes: placed.ids, active: active, highest: highest)
    )
    .offset(y: -scroll)
  }

  private typealias Hidden = (
    above: ReversedCollection<ArraySlice<NoteLayout.Place<Int>>>, below: ArraySlice<NoteLayout.Place<Int>>
  )

  private func hidden(_ places: [NoteLayout.Place<Int>], height: CGFloat) -> Hidden {
    let top = scroll + headHeight
    let bottom = scroll + height - 16
    let first = NoteLayout.hidden(places, visible: top...max(top, bottom))
    guard !first.below.isEmpty || !first.above.isEmpty else { return first }
    // The foot covers some of the margin itself.
    return NoteLayout.hidden(places, visible: top...max(top, scroll + height - footHeight * 0.75))
  }

  /// A single note further down is worth naming. More are counted.
  private func next(_ hidden: Hidden) -> MarginNote? {
    guard hidden.below.count == 1, hidden.above.isEmpty else { return nil }
    return hidden.below.first.map { notes[$0.id] }
  }

  private var headHeight: CGFloat { HeadView.height(of: head, theme, width) }

  /// The highest place a note may have, from the top of the first page. That page begins beside the head, and a note
  /// there would lie under it without anybody being able to scroll to it. It is the same wherever the document is
  /// scrolled to, so that no note moves because of that.
  public static func highest(
    under head: MarginHead, width: CGFloat = Measure.margin, textScale: CGFloat = 1
  ) -> CGFloat {
    highest(under: head, Theme(textScale: textScale * Theme.marginScale(width)), width)
  }

  private static func highest(under head: MarginHead, _ theme: Theme, _ width: CGFloat) -> CGFloat {
    (HeadView.height(of: head, theme, width) + NotesWindow.softness).rounded()
  }

  private var footHeight: CGFloat { 48 + theme.line(34) }

  /// How high the middle of a new note can be, so that all of it has room under the head.
  private var firstPlaceToWrite: CGFloat {
    let new = MarginNote(id: "", kind: .writing(quote: nil), title: "", anchor: 0)
    return headHeight + NotesWindow.softness + measure.height(
      of: new, isActive: false, scale: theme.textScale, width: width) / 2
  }

  /// How high a note is, for whoever makes room for it.
  public static func height(
    of note: MarginNote, isActive: Bool, width: CGFloat = Measure.margin, textScale: CGFloat = 1
  ) -> CGFloat {
    let theme = Theme(textScale: textScale * Theme.marginScale(width))
    return NoteMeasure().height(of: note, isActive: isActive, scale: theme.textScale, width: width)
  }
}

extension View {
  /// A row on its way under the head. What is hardly seen any more can't be pressed either.
  fileprivate func goesUnder(_ share: CGFloat) -> some View { opacity(share).allowsHitTesting(share >= 0.5) }
}

/// Where the notes can be seen: they fade out under the head, and above the foot when it says something.
private struct NotesWindow: View {
  /// From the foot of the head to where the notes are whole.
  static let softness = NoteLayout.underHead

  let head: CGFloat
  let foot: CGFloat
  let isSoft: Bool

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: head - 8)
      edge(from: .top).frame(height: 8 + Self.softness)
      Color.black
      if foot > 0 {
        edge(from: .bottom).frame(height: foot * 0.25)
        Color.clear.frame(height: foot * 0.75)
      }
    }
  }

  @ViewBuilder private func edge(from side: UnitPoint) -> some View {
    if isSoft {
      LinearGradient(colors: [.clear, .black], startPoint: side, endPoint: side == .top ? .bottom : .top)
    } else {
      Color.black
    }
  }
}

/// Counts what is out of view, and goes to it.
private struct FootView: View {
  let above: Int
  let below: Int
  let next: MarginNote?
  let onAbove: () -> Void
  let onBelow: () -> Void
  let onPutBack: (String) -> Void
  let onUse: (String) -> Void
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  var body: some View {
    let words = Words.current.margin
    ZStack(alignment: .leading) {
      if let next {
        NoteRow(
          note: next, isActive: false, height: theme.line(38), detail: words.further(next.place), onGo: onBelow,
          onButton: { next.isHeld ? onPutBack(next.id) : onUse(next.id) }, onPoint: { _ in }
        )
        .offset(y: -7)
        .transition(.opacity)
      } else if above + below > 0 {
        HStack(spacing: 4) {
          if above > 0 { count(words.above(above), .previous, onAbove) }
          if below > 0 { count(words.below(below), .next, onBelow) }
        }
        .padding(.leading, Measure.noteLeading - 10)
        .offset(y: 10)
        .transition(.opacity)
      }
    }
    .frame(width: marginWidth, alignment: .leading)
    .frame(maxHeight: .infinity)
    .animation(theme.animation(.hover), value: [above, below])
  }

  private func count(_ text: String, _ art: IconArt, _ action: @escaping () -> Void) -> some View {
    QuietButton(name: text, help: "", size: CGSize(width: 60, height: 28), ground: .warm, action: action) {
      HStack(spacing: 5) {
        Text(text)
          .font(theme.font(.count).monospacedDigit())
        Icon(art, size: 14)
      }
      .foregroundStyle(theme.margin.soft.color)
      .padding(.horizontal, 10)
    }
  }
}
