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
  private let levels: [NoteLevel]?
  private let active: MarginNote.ID?
  private let scroll: CGFloat
  private let isLevel: Bool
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
  @Environment(\.displayScale) private var displayScale
  @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
  @State private var measure = NoteMeasure()
  /// A note that is dealt with makes room for the next one, with its button under the pointer.
  @State private var press = DoublePress()

  /// - Parameters:
  ///   - levels: Where what each note is about is seen now, while the pages change their size. Without them the notes know
  ///     it themselves. They are followed exactly, like `scroll`.
  ///   - active: The note for the blank being filled.
  ///   - scroll: How far the document is scrolled: the point of the document at the top of this view, which is where the
  ///     first page begins before anybody scrolls. It is followed exactly and never animated.
  ///   - isLevel: False while the paper is seen from close by. No arrow would point at its place then.
  ///   - isOnTheWay: Somebody goes through the blanks. Only the one in hand has something to press then.
  ///   - hint: What can be done with the margin, as long as nothing lies on it.
  ///   - onNext: Goes on from the blank in hand, and what is there stays.
  ///   - onHead: The words of the head were pressed.
  ///   - pageInView: As `MarginNote.place` says it. A note that is out of view on another page says on which.
  ///   - chosen: The notes that are chosen to do something with all of them.
  ///   - onChooseNote: One was chosen or let go of. With a range, everything from the last one to it is meant.
  ///   - onPoint: The pointer is on this note, so the app can show the place on the page. Nil when it leaves.
  public init(
    head: MarginHead, notes: [MarginNote], levels: [NoteLevel]? = nil, active: MarginNote.ID? = nil,
    scroll: CGFloat = 0, isLevel: Bool = true, isOnTheWay: Bool = false, hint: String? = nil,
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
    self.levels = levels?.count == notes.count ? levels : nil
    self.active = active
    self.scroll = scroll
    self.isLevel = isLevel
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

  public var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let highest = Self.highest(under: headHeight)
      let placed = measure.placed(
        notes, at: levels, active: active, scale: theme.textScale, width: width, under: highest, step: 1 / displayScale)
      let free = max(size.height, 1)
      let held = NoteLayout.held(placed.staying, under: scroll + highest, to: scroll + free + 400)
      let hidden = hidden(placed, held, height: free)
      let _ = measure.remember(
        above: hidden.above.nearest.map { notes[$0.id].id }, below: hidden.below.nearest.map { notes[$0.id].id })
      // What is held under the head hides the others as the head does.
      let edge = max(headHeight, (held.foot ?? scroll) - scroll)
      let foot = hidden.above.count + hidden.below.count > 0 ? footHeight : 0

      ZStack(alignment: .topLeading) {
        Color.clear
          .contentShape(Rectangle())
          // Nothing lies there, so it is a place to write.
          .onTapGesture(coordinateSpace: .local) {
            // A note that has gone with the first press of a double click lets the second one through.
            guard !press.isLeftOver(on: Self.ground) else { return }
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
        nearNotes(placed, highest, under: edge, height: free)
          .mask(alignment: .topLeading) { window(head: edge, foot: foot, height: free) }
        heldNotes(held, placed, highest, height: free)
          .mask(alignment: .topLeading) { window(head: headHeight, foot: foot, height: free) }
        // What it offers can be pressed down to where the first note may lie.
        HeadView(head: head, onWords: onHead, onOpen: onContents, onOffer: onOffer).equatable()
          .frame(height: headHeight + NotesWindow.softness)
        FootView.counting(
          FootView(
            counts: HiddenCounts(
              above: hidden.above.count, below: hidden.below.count, fades: !placed.isGoingAlong),
            next: next(hidden), pageInView: pageInView, isOnTheWay: isOnTheWay,
            onAbove: { if let id = measure.outOfView.above { act(onGo, id) } },
            onBelow: { if let id = measure.outOfView.below { act(onGo, id) } },
            onPutBack: { act(onPutBack, $0) }, onUse: { act(onUse, $0) })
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

  private static let ground = "ground"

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

  private func window(head: CGFloat, foot: CGFloat, height: CGFloat) -> some View {
    NotesWindow(head: head, foot: foot, isSoft: !theme.reducesTransparency)
      .frame(width: width + Measure.arrowReach, height: height)
      .offset(x: -Measure.arrowReach)
  }

  /// - Parameter edge: What they go under, from the top of this view.
  private func nearNotes(
    _ placed: NoteMeasure.Placed, _ highest: CGFloat, under edge: CGFloat, height: CGFloat
  ) -> some View {
    // A long form has hundreds of notes. Only those near the window are made, and the one in hand.
    func notes(within room: CGFloat) -> Range<Int> {
      NoteLayout.seen(placed.places, from: scroll - room, to: scroll + height + room)
    }
    // Whoever hears the notes one after another goes on to those out of sight.
    let range =
      hasVoiceOver
      ? notes(within: 400) : measure.made(notes(within: Self.ahead), seen: notes(within: Self.edge), of: placed)
    var near = Array(placed.places[range])
    // The one that somebody writes in is there however far they scroll meanwhile, or the keyboard would lose its field.
    for kept in Set([placed.active, placed.writing].compactMap(\.self)).sorted()
    where !near.contains(where: { $0.id == kept }) {
      guard let index = placed.places.firstIndex(where: { $0.id == kept }) else { continue }
      near.insert(placed.places[index], at: index < range.lowerBound ? 0 : near.count)
    }
    // The arrow leads to what is being filled in, or to what comes next.
    let next = active ?? placed.waiting
    return rows(near, in: 8, placed, highest, scrolled: scroll, height: height) { place, made in
      let (note, level) = (made.note, levels?[place.id] ?? made.note.level)
      made.share = NoteLayout.share(of: place, under: scroll + edge)
      made.hasArrow =
        isLevel && note.id == next && !note.isBehind && place.isLevel(with: level.anchor, within: level.reach)
      (made.isChosen, made.isChoosing, made.isOnTheWay) = (chosen.contains(note.id), !chosen.isEmpty, isOnTheWay)
    }
  }

  /// This much over and under the window the notes are made before anybody sees them, one after another.
  private static let ahead: CGFloat = 120
  /// And by here they have to be there.
  private static let edge: CGFloat = 40

  /// Those that stay in view with their page. They lie over the others, which go under them. Their places are measured from
  /// the top of this view, so that nothing has to be done for one that stays where it is while the document is scrolled.
  private func heldNotes(
    _ held: NoteLayout.Held<Int>, _ placed: NoteMeasure.Placed, _ highest: CGFloat, height: CGFloat
  ) -> some View {
    let places = held.places.map { place in
      var place = place
      place.top -= scroll
      return place
    }
    return rows(places, in: 1, placed, highest, scrolled: 0, height: height) { place, made in
      made.share = NoteLayout.share(of: place, under: headHeight)
    }
  }

  /// Lays notes at their places. They follow the paper at once, and move by spring when they are others.
  ///
  /// - Parameters:
  ///   - count: Of the groups they are made in, see `MadeNote.group(of:)`.
  ///   - look: Says how each of them looks.
  private func rows(
    _ places: [NoteLayout.Place<Int>], in count: Int, _ placed: NoteMeasure.Placed, _ highest: CGFloat,
    scrolled scroll: CGFloat, height: CGFloat, _ look: (NoteLayout.Place<Int>, inout MadeNote) -> Void
  ) -> some View {
    let made = places.map { place in
      let note = notes[place.id]
      var made = MadeNote(
        note: note, height: place.height, isActive: note.id == active, turn: turn(of: place, placed))
      look(place, &made)
      return made
    }
    let groups = Dictionary(grouping: zip(made, places)) { $0.0.group(of: count) }
    return ZStack(alignment: .topLeading) {
      ForEach(0..<count, id: \.self) { group in
        let notes = groups[group] ?? []
        AtTheirHeights(tops: Dictionary(notes.map { ($0.id, $1.top) }, uniquingKeysWith: { $1 })) {
          NoteRows(notes.map { $0.0 }) { row($0) }
        }
      }
    }
    .animation(theme.movement(.note), value: Arrangement(notes: placed.ids, active: active, highest: highest))
    .offset(y: -scroll)
    .frame(width: width, height: height, alignment: .topLeading)
  }

  @ViewBuilder private func row(_ made: MadeNote) -> some View {
    let note = made.note
    if note.isOwn {
      RemarkRow(
        note: note, isActive: made.isActive, height: made.height, onGo: { act(onGo, note.id) },
        onWrite: { remarks.onWrite(note.id) }, onType: { remarks.onType($0) }, onDone: remarks.onDone,
        onDelete: { act(remarks.onDelete, note.id) }, onHighlight: remarks.onHighlight, onEdit: remarks.onEdit,
        onPoint: { onPoint($0 ? note.id : nil) }
      )
      .equatable()
    } else {
      NoteRow(
        note: note, isActive: made.isActive, height: made.height, hasArrow: made.hasArrow, isChosen: made.isChosen,
        isChoosing: made.isChoosing, isOnTheWay: made.isOnTheWay,
        onGo: { act(onGo, note.id) },
        onButton: { act(note.isHeld ? onPutBack : onUse, note.id) },
        onChoose: { onChoose(note.id, $0) }, onEditDetails: onEditDetails,
        onIgnore: { act(onIgnore, note.id) }, onLeave: { act(onLeaveEmpty, note.id) },
        onNext: { act({ _ in onNext() }, note.id) },
        onChooseNote: { onChooseNote(note.id, $0) },
        onPoint: { onPoint($0 ? note.id : nil) }
      )
      .equatable()
    }
  }

  /// VoiceOver reads from the head down to the foot, however the notes are grouped and whatever lies over them. Their order
  /// stays the same while the pages change their size.
  private func turn(of place: NoteLayout.Place<Int>, _ placed: NoteMeasure.Placed) -> Double {
    0.5 - Double(placed.turns[place.id]) / 1_000_000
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

  private var headHeight: CGFloat { measure.height(of: head, theme, width) }

  /// The highest place a note may have, from the top of the first page. That page begins beside the head, and a note
  /// there would lie under it without anybody being able to scroll to it. It is the same wherever the document is
  /// scrolled to, so that no note moves because of that.
  public static func highest(
    under head: MarginHead, width: CGFloat = Measure.margin, textScale: CGFloat = 1
  ) -> CGFloat {
    highest(under: HeadView.height(of: head, Theme(textScale: textScale * Theme.marginScale(width)), width))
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

  private static func highest(under head: CGFloat) -> CGFloat { (head + NotesWindow.softness).rounded() }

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
