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
  private let larger: CGFloat
  private let isLevel: Bool
  private let isHeld: Bool
  private let pageInView: String?
  private let onGo: (MarginNote.ID) -> Void
  private let onUse: (MarginNote.ID) -> Void
  private let onPutBack: (MarginNote.ID) -> Void
  private let onChoose: (MarginNote.ID, String) -> Void
  private let onEditDetails: () -> Void
  private let onIgnore: (MarginNote.ID) -> Void
  private let onLeaveEmpty: (MarginNote.ID) -> Void
  private let onPoint: (MarginNote.ID?) -> Void
  private let onNext: () -> Void
  private let isOnTheWay: Bool
  private let hint: String?
  private let chosen: Set<MarginNote.ID>
  private let onChooseNote: (MarginNote.ID, _ isRange: Bool) -> Void
  private let remarks: RemarkActions
  private let onHead: () -> Void
  private let onContents: () -> Void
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
  ///   - larger: How much larger the paper is seen than when the notes were given their places, while a hand changes
  ///     its size. The notes stay beside what they are about, and none of them is made again for it.
  ///   - isLevel: False while the paper is seen from close by. No arrow would point at its place then.
  ///   - isHeld: The paper beside them changes its size, and the notes wait where they are until it rests. They are
  ///     paler meanwhile, and come back as they take their places.
  ///   - isOnTheWay: Somebody goes through the blanks. Only the one in hand has something to press then.
  ///   - hint: What can be done with the margin, as long as nothing lies on it.
  ///   - onNext: Goes on from the blank in hand, and what is there stays.
  ///   - onHead: The words of the head were pressed.
  ///   - pageInView: As `MarginNote.place` says it. A note that is out of view on another page says on which.
  ///   - chosen: The notes that are chosen to do something with all of them.
  ///   - onChooseNote: One was chosen or let go of. With a range, everything from the last one to it is meant.
  ///   - onPoint: The pointer is on this note, so the app can show the place on the page. Nil when it leaves.
  public init(
    head: MarginHead, notes: [MarginNote], active: MarginNote.ID? = nil, scroll: CGFloat = 0, larger: CGFloat = 1,
    isLevel: Bool = true, isHeld: Bool = false, isOnTheWay: Bool = false, hint: String? = nil,
    pageInView: String? = nil, chosen: Set<MarginNote.ID> = [],
    onGo: @escaping (MarginNote.ID) -> Void, onUse: @escaping (MarginNote.ID) -> Void,
    onPutBack: @escaping (MarginNote.ID) -> Void,
    onChoose: @escaping (MarginNote.ID, String) -> Void = { _, _ in }, onEditDetails: @escaping () -> Void = {},
    onIgnore: @escaping (MarginNote.ID) -> Void = { _ in },
    onLeaveEmpty: @escaping (MarginNote.ID) -> Void = { _ in }, onNext: @escaping () -> Void = {},
    onChooseNote: @escaping (MarginNote.ID, _ isRange: Bool) -> Void = { _, _ in },
    onPoint: @escaping (MarginNote.ID?) -> Void = { _ in }, remarks: RemarkActions = RemarkActions(),
    onHead: @escaping () -> Void = {}, onContents: @escaping () -> Void = {},
    onOffer: @escaping (MarginHead.Offer.ID) -> Void = { _ in }
  ) {
    (self.isOnTheWay, self.hint, self.onNext, self.onContents) = (isOnTheWay, hint, onNext, onContents)
    self.chosen = chosen
    self.onChooseNote = onChooseNote
    self.onOffer = onOffer
    self.onHead = onHead
    self.remarks = remarks
    self.head = head
    self.notes = notes
    self.active = active
    self.scroll = scroll
    self.larger = larger
    self.isLevel = isLevel
    self.isHeld = isHeld
    self.pageInView = pageInView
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
  /// How strong the notes are while they wait for the paper to rest.
  private static var heldStrength: Double { 0.45 }

  public var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let highest = Self.highest(under: head, theme, width)
      let placed = measure.placed(
        notes, active: active, scale: theme.textScale, width: width, under: highest, larger: larger)
      let free = max(size.height, 1)
      let held = NoteLayout.held(placed.staying, under: scroll + highest, to: scroll + free + 400)
      let hidden = hidden(placed, held, height: free)
      // What is held under the head hides the others as the head does.
      let edge = max(headHeight, (held.foot ?? scroll) - scroll)
      let foot = hidden.above.count + hidden.below.count > 0 ? footHeight : 0

      ZStack(alignment: .topLeading) {
        Color.clear
          .contentShape(Rectangle())
          // Nothing lies there, so it is a place to write.
          .onTapGesture(coordinateSpace: .local) {
            remarks.onGround(max($0.y, firstPlaceToWrite(under: edge)) + scroll)
          }
          .accessibilityHidden(true)
        if let hint, notes.isEmpty {
          Text(hint)
            .font(.system(size: MarginTitle.detailSize * theme.textScale))
            .foregroundStyle(theme.margin.soft.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Measure.noteLeading)
            .padding(.trailing, Measure.noteCrossRoom)
            .padding(.top, headHeight + Self.overHint)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
        Group {
          visibleNotes(placed, highest, under: edge, height: free)
            .mask(alignment: .topLeading) { window(head: edge, foot: foot, height: free) }
          heldNotes(held, placed, highest, height: free)
            .mask(alignment: .topLeading) { window(head: headHeight, foot: foot, height: free) }
        }
        // Only the strength changes with time. Where the notes lie changes at once.
        .animation(.easeOut(duration: isHeld ? 0.08 : 0.2)) { $0.opacity(isHeld ? Self.heldStrength : 1) }
        // What it offers can be pressed down to where the first note may lie.
        HeadView(head: head, onWords: onHead, onOpen: onContents, onOffer: onOffer)
          .frame(height: headHeight + NotesWindow.softness)
        FootView(
          above: hidden.above.count, below: hidden.below.count, next: next(hidden),
          pageInView: pageInView, isOnTheWay: isOnTheWay,
          onAbove: { if let first = hidden.above.nearest { act(onGo, notes[first.id].id) } },
          onBelow: { if let first = hidden.below.nearest { act(onGo, notes[first.id].id) } },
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

  private func window(head: CGFloat, foot: CGFloat, height: CGFloat) -> some View {
    NotesWindow(head: head, foot: foot, isSoft: !theme.reducesTransparency)
      .frame(width: width + Measure.arrowReach, height: height)
      .offset(x: -Measure.arrowReach)
  }

  /// - Parameter edge: What they go under, from the top of this view.
  private func visibleNotes(
    _ placed: NoteMeasure.Placed, _ highest: CGFloat, under edge: CGFloat, height: CGFloat
  ) -> some View {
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
    let edge = scroll + edge
    return ZStack(alignment: .topLeading) {
      ForEach(near) { item in
        let (note, place) = (item.note, item.place)
        if note.isOwn {
          remark(note, place, at: place.top, under: edge, turn: turn(of: note, placed))
        } else {
          NoteRow(
            note: note, isActive: note.id == active, height: place.height,
            hasArrow: isLevel && note.id == next && !note.isBehind
              && place.isLevel(with: note.anchor * larger, within: note.reach * larger),
            isChosen: chosen.contains(note.id), isChoosing: !chosen.isEmpty, isOnTheWay: isOnTheWay,
            onGo: { act(onGo, note.id) },
            onButton: { act(note.isHeld ? onPutBack : onUse, note.id) },
            onChoose: { onChoose(note.id, $0) }, onEditDetails: onEditDetails,
            onIgnore: { act(onIgnore, note.id) }, onLeave: { act(onLeaveEmpty, note.id) },
            onNext: { act({ _ in onNext() }, note.id) },
            onChooseNote: { onChooseNote(note.id, $0) },
            onPoint: { onPoint($0 ? note.id : nil) }
          )
          .equatable()
          .goesUnder(NoteLayout.share(of: place, under: edge))
          .offset(y: place.top)
          .accessibilitySortPriority(turn(of: note, placed))
          .transition(theme.arrival(x: -18))
        }
      }
    }
    .modifier(goingAlong(placed, highest, scrolled: scroll, height: height))
  }

  /// Those that stay in view with their page. They lie over the others, which go under them. Their places are measured from
  /// the top of this view, so that nothing has to be done for one that stays where it is while the document is scrolled.
  private func heldNotes(
    _ held: NoteLayout.Held<Int>, _ placed: NoteMeasure.Placed, _ highest: CGFloat, height: CGFloat
  ) -> some View {
    ZStack(alignment: .topLeading) {
      ForEach(held.places.map { NearNote(note: notes[$0.id], place: $0) }) { item in
        remark(
          item.note, item.place, at: item.place.top - scroll, under: scroll + headHeight,
          turn: turn(of: item.note, placed))
      }
    }
    .modifier(goingAlong(placed, highest, scrolled: 0, height: height))
  }

  private func remark(
    _ note: MarginNote, _ place: NoteLayout.Place<Int>, at top: CGFloat, under edge: CGFloat, turn: Double
  ) -> some View {
    RemarkRow(
      note: note, isActive: note.id == active, height: place.height, onGo: { act(onGo, note.id) },
      onWrite: { remarks.onWrite(note.id) }, onType: { remarks.onType($0) }, onDone: remarks.onDone,
      onDelete: { act(remarks.onDelete, note.id) }, onHighlight: remarks.onHighlight, onEdit: remarks.onEdit,
      onPoint: { onPoint($0 ? note.id : nil) }
    )
    .equatable()
    .goesUnder(NoteLayout.share(of: place, under: edge))
    .offset(y: top)
    .accessibilitySortPriority(turn)
    .transition(.opacity)
  }

  private func goingAlong(
    _ placed: NoteMeasure.Placed, _ highest: CGFloat, scrolled scroll: CGFloat, height: CGFloat
  ) -> GoingAlong {
    GoingAlong(
      size: CGSize(width: width, height: height), scroll: scroll,
      arrangement: Arrangement(notes: placed.ids, active: active, highest: highest))
  }

  /// Follows the paper at once, and moves by spring when the notes are others.
  private struct GoingAlong: ViewModifier {
    let size: CGSize
    let scroll: CGFloat
    let arrangement: Arrangement
    @Themed private var theme

    func body(content: Content) -> some View {
      content
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(theme.movement(.note), value: arrangement)
        .offset(y: -scroll)
    }
  }

  /// VoiceOver reads from the head down to the foot, also where some of the notes lie over the others.
  private func turn(of note: MarginNote, _ placed: NoteMeasure.Placed) -> Double {
    placed.staying.isEmpty ? 0 : 0.5 - note.anchor / 100_000_000
  }

  /// How many are out of view on one side, and the one of them that is reached first.
  private struct OutOfView {
    var count = 0
    var nearest: NoteLayout.Place<Int>?
  }
  private typealias Hidden = (above: OutOfView, below: OutOfView)

  private func hidden(_ placed: NoteMeasure.Placed, _ held: NoteLayout.Held<Int>, height: CGFloat) -> Hidden {
    let first = hidden(placed, held, to: scroll + height - 16)
    guard first.below.count + first.above.count > 0 else { return first }
    // The foot covers some of the margin itself.
    return hidden(placed, held, to: scroll + height - footHeight * 0.75)
  }

  private func hidden(_ placed: NoteMeasure.Placed, _ held: NoteLayout.Held<Int>, to bottom: CGFloat) -> Hidden {
    let top = scroll + headHeight
    let edge = max(top, held.foot ?? top)
    let others = NoteLayout.hidden(placed.places, visible: edge...max(edge, bottom))
    let staying = NoteLayout.hidden(held.places, visible: top...max(top, bottom))
    let last = held.gone + held.places.count
    let above = [
      others.above.first, staying.above.first ?? (held.gone > 0 ? placed.staying[held.gone - 1].place : nil),
    ]
    let below = [
      others.below.first, staying.below.first ?? (last < placed.staying.count ? placed.staying[last].place : nil),
    ]
    return (
      OutOfView(
        count: others.above.count + held.gone + staying.above.count,
        nearest: above.compactMap { $0 }.max { $0.top < $1.top }),
      OutOfView(
        count: others.below.count + placed.staying.count - last + staying.below.count,
        nearest: below.compactMap { $0 }.min { $0.top < $1.top })
    )
  }

  /// A single note further down is worth naming. More are counted.
  private func next(_ hidden: Hidden) -> MarginNote? {
    guard hidden.below.count == 1, hidden.above.count == 0 else { return nil }
    return hidden.below.nearest.map { notes[$0.id] }
  }

  /// From the head to the words on an empty margin.
  private static let overHint: CGFloat = 20

  private var headHeight: CGFloat { HeadView.height(of: head, theme, width) }

  /// The highest place a note may have, from the top of the first page. That page begins beside the head, and a note
  /// there would lie under it without anybody being able to scroll to it. It is the same wherever the document is
  /// scrolled to, so that no note moves because of that.
  public static func highest(
    under head: MarginHead, width: CGFloat = Measure.margin, textScale: CGFloat = 1
  ) -> CGFloat {
    highest(under: head, Theme(textScale: textScale * Theme.marginScale(width)), width)
  }

  /// How much of the margin is taken under its head while somebody is at a place on the paper, by notes that stay in view
  /// with their pages. Whoever brings the note of that place into view needs room under those as well.
  ///
  /// - Parameters:
  ///   - anchor: Where that is, from the top of the first page.
  ///   - id: Its own note.
  public static func held(
    among notes: [MarginNote], at anchor: CGFloat, besides id: MarginNote.ID, under highest: CGFloat,
    width: CGFloat = Measure.margin, textScale: CGFloat = 1
  ) -> CGFloat {
    let (measure, scale) = (NoteMeasure(), Theme(textScale: textScale * Theme.marginScale(width)).textScale)
    return notes.reduce(0) { room, note in
      guard let page = note.stays, note.id != id, page.lowerBound <= anchor else { return room }
      let height = measure.height(of: note, isActive: false, scale: scale, width: width)
      return NoteLayout.end(of: page, height: height, under: highest) > anchor
        ? room + height + Measure.noteSpacing : room
    }
  }

  private static func highest(under head: MarginHead, _ theme: Theme, _ width: CGFloat) -> CGFloat {
    (HeadView.height(of: head, theme, width) + NotesWindow.softness).rounded()
  }

  private var footHeight: CGFloat { 48 + theme.line(34) }

  /// How high the middle of a new note can be, so that all of it has room under the head.
  private func firstPlaceToWrite(under edge: CGFloat) -> CGFloat {
    let new = MarginNote(id: "", kind: .writing(quote: nil), title: "", anchor: 0)
    return edge + NotesWindow.softness + measure.height(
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
