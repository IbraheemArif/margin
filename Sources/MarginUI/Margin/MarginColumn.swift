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

/// The margin: its ground, the head that says how things stand, the notes, and the count of those out of view.
///
/// It is `Measure.arrowReach` wider than the margin itself, on the left, because the arrows cross the paper's edge. Lay
/// it over the canvas with that part on the paper. That part lets clicks through.
public struct MarginColumn: View {
  private let head: MarginHead
  private let notes: [MarginNote]
  private let active: MarginNote.ID?
  private let scroll: CGFloat
  private let paperTop: CGFloat?
  private let onGo: (MarginNote.ID) -> Void
  private let onUse: (MarginNote.ID) -> Void
  private let onPutBack: (MarginNote.ID) -> Void
  private let onDelete: (MarginNote.ID) -> Void
  private let onChoose: (MarginNote.ID, String) -> Void
  private let onEditDetails: () -> Void
  private let onIgnore: (MarginNote.ID) -> Void
  private let onPoint: (MarginNote.ID?) -> Void
  private let chosen: Set<MarginNote.ID>
  private let onChooseNote: (MarginNote.ID, _ isRange: Bool) -> Void
  private let remarks: RemarkActions
  private let onHead: () -> Void
  private let onOffer: (MarginHead.Offer.ID) -> Void

  @Themed private var theme
  @State private var measure = NoteMeasure()
  /// A note that is dealt with makes room for the next one, with its button under the pointer.
  @State private var press = DoublePress()

  /// - Parameters:
  ///   - active: The note for the blank being filled.
  ///   - scroll: How far the document is scrolled: the point of the document at the top of this view. Negative while
  ///     the paper starts further down. It is followed exactly and never animated.
  ///   - paperTop: How far the first page is from the top of this view before anybody scrolls. Nil if it begins below the
  ///     head.
  ///   - chosen: The notes that are chosen to do something with all of them.
  ///   - onChooseNote: One was chosen or let go of. With a range, everything from the last one to it is meant.
  ///   - onPoint: The pointer is on this note, so the app can show the place on the page. Nil when it leaves.
  public init(
    head: MarginHead, notes: [MarginNote], active: MarginNote.ID? = nil, scroll: CGFloat = 0,
    paperTop: CGFloat? = nil, chosen: Set<MarginNote.ID> = [],
    onGo: @escaping (MarginNote.ID) -> Void, onUse: @escaping (MarginNote.ID) -> Void,
    onPutBack: @escaping (MarginNote.ID) -> Void,
    onDelete: @escaping (MarginNote.ID) -> Void = { _ in },
    onChoose: @escaping (MarginNote.ID, String) -> Void = { _, _ in }, onEditDetails: @escaping () -> Void = {},
    onIgnore: @escaping (MarginNote.ID) -> Void = { _ in },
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
    self.paperTop = paperTop
    self.onGo = onGo
    self.onUse = onUse
    self.onPutBack = onPutBack
    self.onDelete = onDelete
    self.onChoose = onChoose
    self.onEditDetails = onEditDetails
    self.onIgnore = onIgnore
    self.onPoint = onPoint
  }

  /// Where the small sheet of a page held back lies, from the top left of this view, for `PageFlight`.
  ///
  /// - Parameter textScale: How much larger than usual the person reads.
  public static func sheetFrame(
    of id: MarginNote.ID, in notes: [MarginNote], active: MarginNote.ID?, scroll: CGFloat, highest: CGFloat = 0,
    textScale: CGFloat = 1
  ) -> CGRect? {
    let measure = NoteMeasure()
    let items = notes.map {
      NoteLayout.Item(
        id: $0.id, anchor: $0.anchor, height: measure.height(of: $0, isActive: $0.id == active, scale: textScale))
    }
    guard let place = NoteLayout.places(for: items, active: active, top: highest).first(where: { $0.id == id }) else {
      return nil
    }
    let size = NoteMeasure.sheet(notes.first { $0.id == id }?.shape ?? 1.3)
    return CGRect(
      x: Measure.arrowReach + Measure.noteLeading + (NoteMeasure.pageWidth - size.width) / 2,
      y: place.middle - size.height / 2 - scroll, width: size.width, height: size.height)
  }

  public var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let items = notes.map {
        NoteLayout.Item(
          id: $0.id, anchor: $0.anchor,
          height: measure.height(of: $0, isActive: $0.id == active, scale: theme.textScale))
      }
      let highest = Self.highest(under: head, paperTop: paperTop, textScale: theme.textScale)
      let places = NoteLayout.places(for: items, active: active, top: highest)
      let free = max(size.height, 1)
      let hidden = hidden(places, height: free)

      ZStack(alignment: .topLeading) {
        // The margin lies a little above the desk on its other side.
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.3), startPoint: .leading, endPoint: .trailing)
          .frame(width: 34)
          .offset(x: Measure.margin)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        MarginGround(paperTop: -scroll)
          .contentShape(Rectangle())
          // Nothing lies there, so it is a place to write.
          .onTapGesture(coordinateSpace: .local) { remarks.onGround($0.y + scroll) }
        visibleNotes(places, height: free)
          .mask(alignment: .topLeading) {
            NotesWindow(
              head: headHeight, foot: hidden.above.isEmpty && hidden.below.isEmpty ? 0 : footHeight,
              isSoft: !theme.reducesTransparency
            )
            .frame(width: Measure.margin + Measure.arrowReach, height: free)
            .offset(x: -Measure.arrowReach)
          }
        HeadView(head: head, onOpen: onHead, onOffer: onOffer)
          .frame(height: headHeight)
        FootView(
          above: hidden.above.count, below: hidden.below.count, next: next(hidden),
          onAbove: { if let id = hidden.above.first { act(onGo, id) } },
          onBelow: { if let id = hidden.below.first { act(onGo, id) } },
          onPutBack: { act(onPutBack, $0) }, onUse: { act(onUse, $0) }
        )
        .frame(height: footHeight)
        .frame(height: free, alignment: .bottom)
      }
      .frame(width: Measure.margin, height: size.height, alignment: .topLeading)
      .offset(x: Measure.arrowReach)
    }
    .frame(width: Measure.margin + Measure.arrowReach)
    .answersToPointer(leading: Measure.arrowReach)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.margin.margin)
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
  }

  private func visibleNotes(_ places: [NoteLayout.Place<MarginNote.ID>], height: CGFloat) -> some View {
    let byID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    // A long form has hundreds of notes. Only those near the window are made.
    let near = (scroll - 400)...(scroll + height + 400)
    // The arrow leads to what is being filled in, or to what comes next.
    let next = active ?? notes.first { $0.waits }?.id
    return ZStack(alignment: .topLeading) {
      ForEach(places.filter { near.contains($0.middle) || $0.id == active }, id: \.id) { place in
        if let note = byID[place.id], note.isOwn {
          RemarkRow(
            note: note, isActive: note.id == active, height: place.height, onGo: { act(onGo, note.id) },
            onWrite: { remarks.onWrite(note.id) }, onType: { remarks.onType($0) }, onDone: remarks.onDone,
            onDelete: { act(remarks.onDelete, note.id) }, onHighlight: remarks.onHighlight, onEdit: remarks.onEdit,
            onPoint: { onPoint($0 ? note.id : nil) }
          )
          .equatable()
          .offset(y: place.top)
          .transition(.opacity)
        } else if let note = byID[place.id] {
          NoteRow(
            note: note, isActive: note.id == active, height: place.height, hasArrow: note.id == next,
            isChosen: chosen.contains(note.id), isChoosing: !chosen.isEmpty,
            onGo: { act(onGo, note.id) },
            onButton: { act(note.isHeld ? onPutBack : onUse, note.id) },
            onDelete: { act(onDelete, note.id) },
            onChoose: { onChoose(note.id, $0) }, onEditDetails: onEditDetails,
            onIgnore: { act(onIgnore, note.id) }, onChooseNote: { onChooseNote(note.id, $0) },
            onPoint: { onPoint($0 ? note.id : nil) }
          )
          .equatable()
          .offset(y: place.top)
          .transition(theme.arrival(x: -18))
        }
      }
    }
    .frame(width: Measure.margin, height: height, alignment: .topLeading)
    .animation(theme.movement(.note), value: Arrangement(notes: notes.map(\.id), active: active))
    .offset(y: -scroll)
  }

  private func hidden(
    _ places: [NoteLayout.Place<MarginNote.ID>], height: CGFloat
  ) -> (above: [String], below: [String]) {
    let top = scroll + headHeight
    let bottom = scroll + height - 16
    let first = NoteLayout.hidden(places, visible: top...max(top, bottom))
    guard !first.below.isEmpty || !first.above.isEmpty else { return first }
    // The foot covers some of the margin itself.
    return NoteLayout.hidden(places, visible: top...max(top, scroll + height - footHeight * 0.75))
  }

  /// A single note further down is worth naming. More are counted.
  private func next(_ hidden: (above: [String], below: [String])) -> MarginNote? {
    guard hidden.below.count == 1, hidden.above.isEmpty else { return nil }
    return notes.first { $0.id == hidden.below.first }
  }

  private var headHeight: CGFloat { Self.height(of: head, theme) }

  private static func height(of head: MarginHead, _ theme: Theme) -> CGFloat {
    14 + (29 * theme.displayScale).rounded() + 5 + (head.offers.isEmpty ? theme.line(18) : Measure.press + 8) + 16
  }

  /// The highest place a note may have, from the top of the first page. In a low window that page begins beside the head,
  /// and a note there would lie under it without anybody being able to scroll to it. It is the same wherever the
  /// document is scrolled to, so that no note moves because of that.
  public static func highest(under head: MarginHead, paperTop: CGFloat?, textScale: CGFloat = 1) -> CGFloat {
    guard let paperTop else { return 0 }
    return max(height(of: head, Theme(textScale: textScale)) + NotesWindow.softness - paperTop, 0).rounded()
  }

  private var footHeight: CGFloat { 48 + theme.line(34) }
}

/// Where the notes can be seen: they fade out under the head, and above the foot when it says something.
private struct NotesWindow: View {
  /// From the foot of the head to where the notes are whole.
  static let softness: CGFloat = 16

  let head: CGFloat
  let foot: CGFloat
  let isSoft: Bool

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: head - 8)
      edge(from: .top).frame(height: 24)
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

/// Stays at the top while the notes go under it.
private struct HeadView: View {
  let head: MarginHead
  let onOpen: () -> Void
  let onOffer: (MarginHead.Offer.ID) -> Void
  @State private var isHovered = false
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button(action: onOpen) {
        HStack(alignment: .top, spacing: 4) {
          lines
          Spacer(minLength: 0)
          Image(systemName: "list.bullet")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle((isHovered ? theme.text : theme.softOnMargin).color)
            .frame(width: 28, height: 28)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .help(Words.current.index.open)
      .accessibilityElement(children: .combine)
      .accessibilityHint(Words.current.index.open)
      .accessibilityAddTraits([.isHeader, .updatesFrequently])
      if !head.offers.isEmpty {
        HStack(spacing: 6) {
          ForEach(head.offers) { offer in
            MarginButton(offer.title, kind: offer.id == .notNeeded ? .cream : .outlineOnGreen, size: .small) {
              onOffer(offer.id)
            }
          }
        }
        .transition(.opacity)
      }
    }
    .padding(.top, 14)
    .padding(.leading, Measure.noteLeading)
    // The cross of what it opens comes to the same place.
    .padding(.trailing, Measure.noteCross - Measure.press / 2)
    .frame(width: Measure.margin, alignment: .topLeading)
    .frame(maxHeight: .infinity, alignment: .top)
    // Notes that have gone under the head can't be pressed through it.
    .contentShape(Rectangle())
    .onTapGesture {}
    .animation(theme.animation(.hover), value: head)
    // It lies over the notes, and would be read after them.
    .accessibilityElement(children: .contain)
    .accessibilitySortPriority(1)
  }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 5) {
      DisplayLine(head.title, type: .margin)
        .foregroundStyle(theme.text.color)
        .id(head.title)
        .transition(.opacity)
      if head.offers.isEmpty {
        Text(head.detail)
          .font(.system(size: 12.5 * theme.textScale))
          .foregroundStyle(theme.softOnMargin.color)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
          .frame(height: theme.line(18))
          .id(head.detail)
          .transition(.opacity)
      }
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

  var body: some View {
    let words = Words.current.margin
    ZStack(alignment: .leading) {
      if let next {
        NoteRow(
          note: next, isActive: false, height: theme.line(36), detail: words.further(next.place), onGo: onBelow,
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
    .frame(width: Measure.margin, alignment: .leading)
    .frame(maxHeight: .infinity)
    .animation(theme.animation(.hover), value: [above, below])
  }

  private func count(_ text: String, _ art: IconArt, _ action: @escaping () -> Void) -> some View {
    QuietButton(name: text, help: "", size: CGSize(width: 60, height: 28), action: action) {
      HStack(spacing: 5) {
        Text(text)
          .font(theme.font(.count).monospacedDigit())
        Icon(art, size: 14)
      }
      .foregroundStyle(theme.softOnMargin.color)
      .padding(.horizontal, 10)
    }
  }
}
