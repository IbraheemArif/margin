import SwiftUI
import UniformTypeIdentifiers

/// What can be done with pages in the strip, apart from going to them and moving them.
public struct PageActions {
  let onTurn: (Set<PageItem.ID>) -> Void
  let onHoldBack: (Set<PageItem.ID>) -> Bool
  let onDelete: (Set<PageItem.ID>) -> Void
  let onPutBack: (PageItem.ID, _ gap: Int?) -> Void

  /// - Parameters:
  ///   - onHoldBack: Returns false if they can't be taken out of the copy.
  ///   - onPutBack: With the gap it was dragged to. Without one it goes back to where it was.
  public init(
    onTurn: @escaping (Set<PageItem.ID>) -> Void, onHoldBack: @escaping (Set<PageItem.ID>) -> Bool,
    onDelete: @escaping (Set<PageItem.ID>) -> Void, onPutBack: @escaping (PageItem.ID, _ gap: Int?) -> Void
  ) {
    (self.onTurn, self.onHoldBack, self.onDelete, self.onPutBack) = (onTurn, onHoldBack, onDelete, onPutBack)
  }
}

/// The pages, one under the other, and under them the ones that aren't in the copy. A click goes to one. They can be
/// chosen, carried to another place, and joined by files from outside.
public struct PageStrip<Menu: View>: View {
  private let pages: [PageItem]
  private let staying: [StayingPage]
  private let size: PagesSize
  /// Only `CurrentPage` follows it, so that scrolling through hundreds doesn't go through all of them.
  private let now: @MainActor () -> PageItem.ID?
  /// Each page asks for its own picture, for the same reason.
  private let picture: @MainActor (PageItem.ID) -> PageImages
  @Binding private var selection: Set<PageItem.ID>
  private let accepts: [UTType]
  private let onGo: (PageItem.ID) -> Void
  private let onMove: (Set<PageItem.ID>, _ gap: Int) -> Void
  private let onSee: (Range<Int>) -> Void
  private let onInsert: Insert
  private let actions: PageActions?
  private let drop: LeaveOutDrop?
  private let onAddBlank: (() -> Void)?
  private let onAddFiles: () -> Void
  private let onCarryOut: (Set<PageItem.ID>, CGPoint) -> Bool
  private let menu: (Set<PageItem.ID>) -> Menu

  /// Takes what was dropped, and the index the new pages start at. Returns false to refuse. `isOver` is called when
  /// nothing more will come of it, whether pages came or not.
  public typealias Insert = ([NSItemProvider], _ index: Int, _ isOver: @escaping @MainActor () -> Void) -> Bool

  @Themed private var theme
  @State private var carry: Carry?
  /// The pages in hand were handed on or went back, and the rest of this drag does nothing.
  @State private var isLetGo = false
  /// Where files are held over the pages.
  @State private var incoming: Int?
  /// Files were let go of, and their pages aren't there yet.
  @State private var arrival: Arrival?
  @State private var hold = DropHold()
  /// Which pages can be seen. Only the rows ask for it, so that scrolling doesn't work everything out again.
  @State private var sight = StripSight()
  /// Where choosing pages began.
  @State private var anchor: PageItem.ID?
  @State private var scroller = EdgeScroller()
  @State private var follow = Follow()
  @State private var viewport: CGFloat = 0
  /// On their way to where pages stay, or back.
  @State private var flights: [PageFlight] = []
  /// The page that is left out and was pressed.
  @State private var opened: PageItem.ID?
  /// Where the pages lie that are left out, from the top of the first page.
  @State private var stayingTop: CGFloat = .infinity
  /// A page that goes makes room for the next one, with its sign under the pointer.
  @State private var signPress = DoublePress()
  /// The keyboard came here by itself, or a key was pressed since. Whoever only clicks needs no signs on the page
  /// that they went to.
  @State private var isKeyed = false
  @FocusState private var isFocused: Bool

  /// Where pages go that are let go of.
  enum Place: Equatable {
    /// Counted among the pages that stay in the list.
    case gap(Int)
    /// Out of the copy.
    case staying

    var gap: Int? { if case .gap(let gap) = self { gap } else { nil } }
  }

  /// The gap that is kept for them.
  struct Arrival: Equatable {
    let id = UUID()
    var index: Int
    /// The pages that were there before.
    var known: Set<PageItem.ID>
  }

  /// The pages in hand.
  struct Carry: Equatable {
    var ids: Set<PageItem.ID>
    var held: PageItem.ID
    /// Of the held one as it was taken up. It may be carried far from where it lay.
    var images: PageImages
    /// From the pointer up to the top of the held page.
    var grip: CGFloat
    var top: CGFloat
    var place: Place
    /// Where they were taken from.
    var start: Place
    /// From here on down they would be left out. It is as it was when they were taken up: the gap that opens for a page
    /// moves the place itself down, and back under the pointer again.
    var stayingTop: CGFloat
    /// The gap that waited for the pages of a file when they were taken up. There is only one gap at a time, so it closes.
    var waiting: Arrival?
    /// How much lower the list lies meanwhile. The waiting gap was over them, and what is under the hand must not move.
    var shift: CGFloat = 0
    /// The hand is over the button that leaves them out, or beside it under the pages, where nothing takes them.
    var isOverButton = false
    var isOverFoot = false
    var isLanding = false

    func landing(at top: CGFloat, in gap: Int) -> Carry {
      var landing = self
      (landing.place, landing.top, landing.shift, landing.isLanding) = (.gap(gap), top, 0, true)
      return landing
    }
  }

  /// - Parameters:
  ///   - staying: The pages that aren't in the copy.
  ///   - current: The page that is open. It is asked for wherever it is shown, so it should read something observable.
  ///   - picture: For pages that come without one.
  ///   - accepts: The kinds of file that may be dropped between pages. None turns dropping off.
  ///   - onMove: The pages to move, and the gap they go to, counted among the pages that stay. It is called as soon as
  ///     they are let go of. Reorder the pages before returning, so nothing jumps.
  ///   - onSee: Which pages can be seen, counted through those that stay after the others.
  ///   - actions: For the signs on the pages and the place where pages stay. Without them there are none.
  ///   - drop: The button that leaves out what is dropped on it.
  ///   - onCarryOut: Pages were carried off the strip, to a place that is measured from its top left. Return true to
  ///     take them over, for a drag to another app.
  ///   - menu: The context menu for the pages it is opened on.
  public init(
    pages: [PageItem], staying: [StayingPage] = [], size: PagesSize = .usual,
    current: @escaping @MainActor () -> PageItem.ID?, selection: Binding<Set<PageItem.ID>>,
    picture: @escaping @MainActor (PageItem.ID) -> PageImages = { _ in PageImages() }, accepts: [UTType] = [],
    onSee: @escaping (Range<Int>) -> Void = { _ in },
    onGo: @escaping (PageItem.ID) -> Void, onMove: @escaping (Set<PageItem.ID>, _ gap: Int) -> Void,
    onInsert: @escaping Insert = { _, _, _ in false }, actions: PageActions? = nil, drop: LeaveOutDrop? = nil,
    onAddBlank: (() -> Void)? = nil, onAddFiles: @escaping () -> Void = {},
    onCarryOut: @escaping (Set<PageItem.ID>, CGPoint) -> Bool = { _, _ in false },
    @ViewBuilder menu: @escaping (Set<PageItem.ID>) -> Menu
  ) {
    self.pages = pages
    self.staying = staying
    self.size = size
    now = current
    self.picture = picture
    _selection = selection
    self.accepts = accepts
    self.onGo = onGo
    self.onMove = onMove
    self.onSee = onSee
    self.onInsert = onInsert
    self.actions = actions
    self.drop = drop
    self.onAddBlank = onAddBlank
    self.onAddFiles = onAddFiles
    self.onCarryOut = onCarryOut
    self.menu = menu
  }

  /// The same for a page that is known already.
  public init(
    pages: [PageItem], staying: [StayingPage] = [], size: PagesSize = .usual, current: PageItem.ID?,
    selection: Binding<Set<PageItem.ID>>,
    picture: @escaping @MainActor (PageItem.ID) -> PageImages = { _ in PageImages() },
    onGo: @escaping (PageItem.ID) -> Void, onMove: @escaping (Set<PageItem.ID>, _ gap: Int) -> Void,
    actions: PageActions? = nil, onAddBlank: (() -> Void)? = nil,
    @ViewBuilder menu: @escaping (Set<PageItem.ID>) -> Menu
  ) {
    self.init(
      pages: pages, staying: staying, size: size, current: { current }, selection: selection, picture: picture,
      onGo: onGo, onMove: onMove, actions: actions, onAddBlank: onAddBlank, menu: menu)
  }

  private var current: PageItem.ID? { now() }

  /// Starts with pages in hand, for the gallery.
  package func carrying(_ ids: Set<PageItem.ID>, held: PageItem.ID, top: CGFloat, gap: Int) -> PageStrip {
    var strip = self
    strip._carry = State(
      initialValue: Carry(
        ids: ids, held: held, images: images(of: held), grip: 0, top: top, place: .gap(gap), start: .gap(gap),
        stayingTop: .infinity))
    return strip
  }

  public var body: some View {
    VStack(spacing: 0) {
      if actions != nil, !staying.isEmpty {
        LeftOutRow(count: staying.count, width: size.strip - 16, onGo: goToStaying)
          .transition(.opacity)
      }
      list
    }
    .animation(theme.movement(.note), value: staying.isEmpty)
    .onChange(of: isOverButton) { drop?.light($1) }
  }

  private var list: some View {
    let folded = foldedPages
    let gap = if let carry { carry.place.gap } else { incoming ?? (folded == nil ? arrival?.index : nil) }
    let layout = layout
    let tops = layout.tops
    let lifted = carry.map(indices) ?? []
    let room = room
    let places = places(
      layout, lifted: lifted, gap: gap, room: carry == nil && gap == nil && folded == nil ? nil : room, folded)
    let flying = Set(flights.map(\.id))

    return ScrollView(.vertical) {
      VStack(spacing: 0) {
        StripRows(pages: pages, tops: places.tops, sight: sight) { index, page in
          let isFolded = folded?.contains(index) == true
          thumb(page, index: index)
            .opacity(lifted.contains(index) || flying.contains(page.id) || isFolded ? 0 : 1)
            .animation(theme.animation(.press), value: isFolded)
            .accessibilityHidden(flying.contains(page.id))
            .frame(width: size.thumb, height: layout.heights[index], alignment: .top)
        }
        .frame(width: size.strip, height: places.height, alignment: .top)
        .background(alignment: .top) {
          if let place = gap ?? folded?.lowerBound {
            GapPlace(size: CGSize(width: size.thumb, height: room - PagesSize.overNumber - numberHeight))
              .offset(y: layout.gapTop(lifted: lifted, gap: place))
              .transition(.opacity)
          }
        }
        if let onAddBlank {
          AddPlace(size: size, onBlank: onAddBlank, onFiles: onAddFiles).padding(.top, PagesSize.spacing)
        }
        if let actions, !staying.isEmpty || isTakenFromCopy {
          stayingPlace(actions, flying).padding(.top, PagesSize.spacing + 4)
        }
      }
      // The new pages have come into their gap, and nothing has moved yet.
      .transaction { if folded != nil { ($0.animation, $0.disablesAnimations) = (nil, true) } }
      .onGeometryChange(for: Range<Int>.self) {
        [inSight = InSight(layout, stayingLayout(of: staying), stayingTop), viewport] in
        let top = -$0.frame(in: .named(StripSpace.viewport)).minY
        return inSight.pages(from: top, to: top + viewport)
      } action: {
        sight.seen = $0
        onSee($0)
      }
      .padding(.top, carry?.shift ?? 0)
      .coordinateSpace(.named(StripSpace.content))
      .overlay(alignment: .top) { inTheAir }
      .animation(theme.movement(.note), value: [pages.count, staying.count])
      .padding(.top, PagesSize.top)
      .padding(.bottom, PagesSize.spacing)
      .frame(width: size.strip)
      // With a mouse there may be a bar at the right all the time. It has the room beside the pages, which stay where
      // they are whether it is there or not.
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: viewport, alignment: .topLeading)
      .background { EdgeScrollerView(scroller: scroller, isNarrow: true) }
      .contentShape(Rectangle())
      // Beside the pages it lets go of the chosen ones.
      .onTapGesture {
        isFocused = true
        selection = []
        opened = nil
      }
      .gesture(carrying)
      .onDrop(of: accepts, delegate: dropDelegate())
      .animation(theme.movement(.note), value: gap)
      .animation(theme.animation(.hover), value: gap == nil)
    }
    .scrollIndicators(.automatic)
    .coordinateSpace(.named(StripSpace.viewport))
    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { viewport = $0 })
    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { drop?.strip = $0 })
    .background {
      CurrentPage(now: now, pages: pages) { old, new in
        sight.current = new.id
        guard new.id != nil, carry == nil else { return }
        // Whoever has scrolled away from the page stays there when only its place changes. The strip may only be on its
        // way to it still, because the keys can be quicker.
        let isWithIt = old.index.map { isInView(layout, tops, $0) || isGoing(to: $0) } == true
        if old.id == new.id, !isWithIt { return }
        (follow.goal, follow.isToGo) = (new.index, true)
        // Over a long way, or while one page follows the other quickly, gliding would only be a blur, so then it goes
        // there at once.
        let glides = follow.isCalm() && isNear(old, new) && !theme.reducesMotion
        // Pages that have just come have to have their room first.
        DispatchQueue.main.async {
          guard let index = new.index else { return }
          let top = tops[index] + PagesSize.top
          scroller.reveal(from: top, to: top + layout.heights[index], glides: glides)
          if follow.goal == index { follow.isToGo = false }
        }
      }
    }
    .frame(width: size.strip)
    .focusable()
    .focused($isFocused)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat], action: press)
    .onDeleteCommand { if !chosen.isEmpty { _ = actions?.onHoldBack(chosen) } }
    .onChange(of: isFocused) { if $1 { isKeyed = NSApp?.currentEvent?.type == .keyDown } }
    .onChange(of: Lying(pages: pages, staying: staying)) {
      letFly($0, $1)
      // They have to lie in the gap before they can slide out of it.
      if folded != nil { DispatchQueue.main.async { unfold() } }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.pages.pages)
  }

  // MARK: One page

  private func thumb(_ page: PageItem, index: Int) -> some View {
    StripThumb(
      page: page, size: size, mark: sight.mark(of: page.id), picture: picture, selection: selection,
      hasFocus: isFocused,
      isKeyed: isKeyed, isCarrying: carry != nil, numberHeight: numberHeight, actions: spoken(page),
      onClick: { click(page.id) }, onOpen: { onGo(page.id) }
    ) {
      signs(for: page)
    }
    .contextMenu { menu(targets(page.id)) }
  }

  /// What VoiceOver offers for a page.
  private func spoken(_ page: PageItem) -> [StripThumb.Action] {
    let words = Words.current.pages
    // `Spoken` counts on two, or on five.
    let moves = [
      StripThumb.Action(name: words.moveUp) { nudge([page.id], by: -1) },
      StripThumb.Action(name: words.moveDown) { nudge([page.id], by: 1) },
    ]
    guard let actions else { return moves }
    let pages = targets(page.id)
    return moves + [
      StripThumb.Action(name: words.turnThese(pages.count)) { actions.onTurn(pages) },
      StripThumb.Action(name: words.leaveOutThese(pages.count)) { _ = actions.onHoldBack(pages) },
      StripThumb.Action(name: words.deleteThese(pages.count)) { actions.onDelete(pages) },
    ]
  }

  /// If it is one of those that are chosen, they are about all of them.
  private func signs(for page: PageItem) -> [PageSigns.Sign] {
    guard let actions else { return [] }
    let words = Words.current.pages
    let ids = targets(page.id)
    let isSome = ids.count < self.pages.count
    func sign(
      _ icon: IconArt, _ name: String, help: String? = nil, isEnabled: Bool = true, _ action: @escaping () -> Void
    ) -> PageSigns.Sign {
      PageSigns.Sign(
        icon: icon, name: help ?? name, spoken: ids.count > 1 ? name : words.onPage(name, page.number),
        isEnabled: isEnabled
      ) {
        if !signPress.isLeftOver(on: page.id) { action() }
      }
    }
    return [
      sign(.turn, words.turnThese(ids.count)) { actions.onTurn(ids) },
      sign(.leaveOut, words.leaveOutThese(ids.count), help: words.leaveOutHelp(ids.count), isEnabled: isSome) {
        _ = actions.onHoldBack(ids)
      },
    ]
  }

  private func isNear(_ old: CurrentPage.Place, _ new: CurrentPage.Place) -> Bool {
    guard let from = old.index, let to = new.index else { return false }
    return abs(from - to) < 4
  }

  private func isInView(_ layout: PageStripLayout, _ tops: [CGFloat], _ index: Int) -> Bool {
    guard tops.indices.contains(index) else { return false }
    let top = tops[index] + PagesSize.top - scroller.offset
    return top + layout.heights[index] > 0 && top < viewport
  }

  /// Whether the strip will show this page in a moment. Once somebody scrolls, it no longer glides there.
  private func isGoing(to index: Int) -> Bool { follow.goal == index && (follow.isToGo || scroller.isGliding) }

  // MARK: Pages that arrive

  /// The pages that have come for the gap that is kept, until the strip opens for them.
  private var foldedPages: Range<Int>? {
    guard let arrival, let first = pages.firstIndex(where: { !arrival.known.contains($0.id) }) else { return nil }
    return first..<(pages[first...].firstIndex { arrival.known.contains($0.id) } ?? pages.count)
  }

  /// The pages slide from where they were dropped to their places, and the strip closes round them.
  private func unfold() { if foldedPages != nil { withAnimation(theme.movement(.note)) { arrival = nil } } }

  /// Nothing came for a gap, or nothing more will. It closes unless pages are on their way into it already.
  private func close(_ gap: Arrival) {
    Task {
      try? await Task.sleep(for: .milliseconds(50))
      if arrival == gap { withAnimation(theme.movement(.note)) { arrival = nil } }
      if carry?.waiting == gap { carry?.waiting = nil }
    }
  }

  // MARK: Where they lie

  /// The top of every page as things are now, and how high all of them are together.
  ///
  /// - Parameters:
  ///   - room: How high the gap is, or nil if there is none.
  ///   - folded: The pages that have just come lie in the gap, one on the other, until the strip opens for them.
  private func places(
    _ layout: PageStripLayout, lifted: Set<Int>, gap: Int?, room: CGFloat?, _ folded: Range<Int>?
  ) -> (tops: [CGFloat], height: CGFloat) {
    let tops = layout.tops
    guard let room else { return (tops, layout.total) }
    if let folded {
      let start = tops[folded.lowerBound]
      let end = folded.upperBound < tops.count ? tops[folded.upperBound] : layout.total + PagesSize.spacing
      let less = end - start - room - PagesSize.spacing
      return (
        tops.enumerated().map { folded.contains($0) ? start : $0 < folded.lowerBound ? $1 : $1 - less },
        layout.total - less
      )
    }
    let offsets = layout.offsets(lifted: lifted, gap: gap ?? 0, room: gap == nil ? nil : room)
    // What comes from elsewhere has no place in the list yet.
    return (zip(tops, offsets).map(+), layout.total + (gap != nil && lifted.isEmpty ? room + PagesSize.spacing : 0))
  }

  private var numberHeight: CGFloat { theme.line(15) }

  private var layout: PageStripLayout { layout(of: pages) }

  private func layout(of pages: [PageItem]) -> PageStripLayout {
    PageStripLayout(
      heights: pages.map { $0.height(at: size.thumb) + PagesSize.overNumber + numberHeight },
      spacing: PagesSize.spacing)
  }

  /// One page's height, and a little more for each page under it. The whole height of ten pages would push
  /// everything else out of sight.
  private var room: CGFloat {
    let aspect = carry.flatMap { self.aspect(of: $0.held) } ?? 792 / 612
    let extra = min(CGFloat((carry?.ids.count ?? 1) - 1), 3) * 12
    return PageShape.height(aspect, at: size.thumb) + PagesSize.overNumber + numberHeight + extra
  }

  private func indices(_ carry: Carry) -> Set<Int> {
    Set(pages.indices.filter { carry.ids.contains(pages[$0].id) })
  }

  private func aspect(of id: PageItem.ID) -> CGFloat? {
    pages.first { $0.id == id }?.aspect ?? staying.first { $0.id == id }?.aspect
  }

  /// What a command acts on: the chosen pages, or the one that is open.
  private var chosen: Set<PageItem.ID> {
    selection.isEmpty ? Set([current].compactMap { $0 }) : selection
  }

  private func targets(_ id: PageItem.ID) -> Set<PageItem.ID> {
    selection.contains(id) ? selection : [id]
  }

  // MARK: Pages that are left out

  private func stayingPlace(_ actions: PageActions, _ flying: Set<PageItem.ID>) -> some View {
    let isOver = carry.map { $0.place == .staying && mayStay($0) } ?? false
    return StayingPlace(
      pages: staying, size: size, width: size.strip - 24, layout: stayingLayout(of: staying), words: stayingWords,
      picture: picture,
      isOver: isOver, away: flying.union(carry?.start == .staying ? carry?.ids ?? [] : []), opened: $opened,
      press: signPress, onPutBack: { actions.onPutBack($0, nil) }, onDelete: { actions.onDelete([$0]) }
    )
    .onGeometryChange(
      for: CGFloat.self, of: { $0.frame(in: .named(StripSpace.content)).minY }, action: { stayingTop = $0 })
  }

  /// Pages of the copy are in hand, and could be left out.
  private var isTakenFromCopy: Bool { carry.map { $0.start != .staying && !$0.isLanding } ?? false }

  private var isOverButton: Bool { carry.map { $0.isOverButton && !$0.isLanding && mayStay($0) } ?? false }

  /// What lies over the pages and never scrolls, under their head.
  private var rowHeight: CGFloat { actions == nil || staying.isEmpty ? 0 : LeftOutRow.height }

  /// The end of all there is to scroll, as far away as it may be. Over a long way gliding would only be a blur.
  private func goToStaying() {
    let top = stayingTop + PagesSize.top
    let isNear = abs(top - scroller.offset) < 3 * viewport
    scroller.reveal(
      from: top, to: top + stayingLayout(of: staying).height + PagesSize.spacing,
      glides: isNear && !theme.reducesMotion)
  }

  private func stayingLayout(of staying: [StayingPage]) -> StayingLayout {
    StayingLayout(
      heights: staying.map { PageShape.height($0.aspect, at: size.thumb) }, title: stayingWords.height)
  }

  private var stayingWords: StayingWords {
    StayingWords(size: size, width: size.strip - 24, textScale: theme.textScale)
  }

  /// One page has to be left in the copy.
  private func mayStay(_ carry: Carry) -> Bool { carry.start == .staying || carry.ids.count < pages.count }

  // MARK: On the way there and back

  /// What lies in the strip, to see what has gone from one place to the other.
  private struct Lying: Equatable {
    var pages: [PageItem]
    var staying: [StayingPage]
  }

  private func top(_ id: PageItem.ID, in lying: Lying) -> CGFloat? {
    let layout = layout(of: lying.pages)
    if let index = lying.pages.firstIndex(where: { $0.id == id }) { return layout.tops[index] }
    guard let index = lying.staying.firstIndex(where: { $0.id == id }) else { return nil }
    return placeOfStaying(under: layout) + stayingLayout(of: lying.staying).tops[index]
  }

  /// Where the place of those that are left out begins, also while there is none.
  private func placeOfStaying(under layout: PageStripLayout) -> CGFloat {
    layout.total + (onAddBlank == nil ? 0 : PagesSize.spacing + size.add) + PagesSize.spacing + 4
  }

  private func letFly(_ old: Lying, _ new: Lying) {
    opened = opened.flatMap { id in new.staying.contains { $0.id == id } ? id : nil }
    guard old.staying.map(\.id) != new.staying.map(\.id) else { return }
    let (were, are) = (Set(old.staying.map(\.id)), Set(new.staying.map(\.id)))
    flights.removeAll { flight in !are.contains(flight.id) && !new.pages.contains { $0.id == flight.id } }
    for page in old.pages where are.contains(page.id) && !were.contains(page.id) {
      if let from = top(page.id, in: old), let to = top(page.id, in: new) {
        fly(page.id, page.aspect, goesAway: true, above: from, below: to)
      }
    }
    for page in new.pages where were.contains(page.id) && carry?.ids.contains(page.id) != true {
      if let from = top(page.id, in: old), let to = top(page.id, in: new) {
        fly(page.id, page.aspect, goesAway: false, above: to, below: from)
      }
    }
  }

  /// Sends a page off, or turns it round if it is on its way already.
  private func fly(_ id: PageItem.ID, _ aspect: CGFloat, goesAway: Bool, above: CGFloat, below: CGFloat) {
    guard !theme.reducesMotion else { return }
    var flight = PageFlight(id: id, aspect: aspect, goesAway: goesAway, above: above, below: below)
    if let index = flights.firstIndex(where: { $0.id == id }) {
      // It comes from the hand, and not from where it lay before.
      if flights[index].goesAway == goesAway { flight.above = flights[index].above }
      flights[index] = flight
    } else {
      flights.append(flight)
    }
  }

  private var inTheAir: some View {
    ZStack(alignment: .top) {
      ForEach(flights) { flight in
        FlyingPage(flight: flight, images: images(of: flight.id), width: size.thumb) {
          flights.removeAll { $0.id == flight.id }
        }
      }
      if let carry, let aspect = aspect(of: carry.held) {
        CarriedPages(
          images: images(of: carry),
          size: CGSize(width: size.thumb, height: PageShape.height(aspect, at: size.thumb)), count: carry.ids.count,
          isLanding: carry.isLanding
        )
        .offset(y: carry.top)
      }
    }
  }

  private func images(of id: PageItem.ID) -> PageImages {
    pages.first { $0.id == id }?.image.map { PageImages(sharp: $0) } ?? picture(id)
  }

  private func images(of carry: Carry) -> PageImages {
    let now = images(of: carry.held)
    return now.sharp == nil && carry.images.sharp != nil ? carry.images : now
  }

  // MARK: Clicks and keys

  private func click(_ id: PageItem.ID) {
    isFocused = true
    isKeyed = false
    opened = nil
    let flags = NSEvent.modifierFlags
    let click: PageSelection.Click = flags.contains(.command) ? .toggle : flags.contains(.shift) ? .extend : .plain
    choose(id, click)
    if click == .plain { onGo(id) }
  }

  private func choose(_ id: PageItem.ID, _ click: PageSelection.Click) {
    let start = (selection.isEmpty ? nil : anchor) ?? current
    selection = PageSelection.clicked(id, click, in: pages.map(\.id), selection: selection, anchor: start)
    anchor = click == .extend ? start : id
  }

  private func press(_ key: KeyPress) -> KeyPress.Result {
    if key.key == .escape, carry?.isLanding == false {
      isLetGo = true
      scroller.stop()
      land(moves: false)
      return .handled
    }
    switch PageKey(key, count: pages.count) {
    case nil: return .ignored
    case .all: selection = Set(pages.map(\.id))
    case .move(let step): nudge(chosen, by: step)
    case .go(let step), .extend(let step):
      guard let index = pages.firstIndex(where: { $0.id == current }) else { return .ignored }
      let next = pages[min(max(index + step, 0), pages.count - 1)].id
      choose(next, key.modifiers.contains(.shift) ? .extend : .plain)
      onGo(next)
    }
    isKeyed = true
    return .handled
  }

  private func nudge(_ ids: Set<PageItem.ID>, by step: Int) {
    guard let first = pages.firstIndex(where: { ids.contains($0.id) }) else { return }
    let before = pages[..<first].count { !ids.contains($0.id) }
    let gap = min(max(before + step, 0), pages.count - ids.count)
    guard gap != before || ids.count > 1 else { return }
    withAnimation(theme.movement(.note)) { onMove(ids, gap) }
  }

  // MARK: Carrying

  /// It belongs to the whole list. A page that was scrolled far out of sight is gone from it, and a gesture of its own
  /// would go with it and never end.
  private var carrying: some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(StripSpace.viewport))
      .onChanged { value in
        guard !isLetGo else { return }
        let strip = CGRect(x: 0, y: 0, width: size.strip + 24, height: viewport)
        let fromTop = CGPoint(x: value.location.x, y: value.location.y + rowHeight)
        if let carry, carry.start != .staying, !strip.contains(value.location), onCarryOut(carry.ids, fromTop) {
          isLetGo = true
          scroller.stop()
          withAnimation(theme.animation(.note)) { self.carry = nil }
          return
        }
        if carry == nil || carry?.isLanding == true {
          guard let taken = take(at: value.startLocation) else {
            isLetGo = true
            return
          }
          // Escape is for the pages in hand now.
          isFocused = true
          opened = nil
          arrival = nil
          carry = taken
        }
        follow(value.location)
        // Over the button nothing has to come nearer.
        let y = carry?.isOverButton == true ? viewport / 2 : value.location.y
        scroller.follow(y, height: viewport) { follow(value.location) }
      }
      .onEnded { value in
        scroller.stop()
        defer { isLetGo = false }
        guard !isLetGo, let carry else { return }
        follow(value.location)
        if hypot(value.translation.width, value.translation.height) < 10, self.carry?.place == carry.start {
          // The hand shook a little during a click.
          self.carry = nil
          if let waiting = carry.waiting, pages.allSatisfy({ waiting.known.contains($0.id) }) { arrival = waiting }
          if carry.start == .staying { opened = carry.held } else { click(carry.held) }
        } else {
          land(moves: self.carry?.isOverFoot != true)
        }
      }
  }

  /// What lies under a place in the window of the strip, taken up. Nil beside the pages, and on the signs over them.
  private func take(at place: CGPoint) -> Carry? {
    guard abs(place.x - size.strip / 2) <= size.thumb / 2 + 8 else { return nil }
    let y = place.y + scroller.offset - PagesSize.top
    func isOnSigns(_ count: Int, _ aspect: CGFloat, from top: CGFloat) -> Bool {
      let page = CGSize(width: size.thumb, height: PageShape.height(aspect, at: size.thumb))
      return actions != nil
        && PageSigns.frame(of: count, on: page, size: size)
          .contains(CGPoint(x: place.x - (size.strip - size.thumb) / 2, y: y - top))
    }
    let layout = layout
    // Under a gap that waits for the pages of a file they all lie lower.
    let waiting = carry == nil && foldedPages == nil ? arrival : nil
    let opened = waiting == nil ? 0 : room + PagesSize.spacing
    let tops = layout.tops.enumerated().map { $1 + ($0 >= waiting?.index ?? .max ? opened : 0) }
    if let index = zip(tops, layout.heights).enumerated().first(where: {
      y >= $1.0 - PagesSize.spacing / 2 && y <= $1.0 + $1.1 + PagesSize.spacing / 2
    })?.offset {
      let (page, top) = (pages[index], tops[index])
      let shift = top - layout.tops[index]
      guard !isOnSigns(2, page.aspect, from: top) else { return nil }
      let ids = targets(page.id)
      let gap = Place.gap(pages[..<index].count { !ids.contains($0.id) })
      return Carry(
        ids: ids, held: page.id, images: images(of: page.id), grip: y - top, top: top, place: gap, start: gap,
        stayingTop: placeOfStaying(under: layout) + shift, waiting: waiting, shift: shift)
    }
    let below = stayingLayout(of: staying)
    for (page, top) in zip(staying, below.tops.map({ $0 + stayingTop })) {
      guard y >= top, y <= top + PageShape.height(page.aspect, at: size.thumb) else { continue }
      guard !isOnSigns(2, page.aspect, from: top) else { return nil }
      return Carry(
        ids: [page.id], held: page.id, images: images(of: page.id), grip: y - top, top: top, place: .staying,
        start: .staying,
        stayingTop: stayingTop, waiting: waiting, shift: opened)
    }
    return nil
  }

  /// Keeps the held page under the pointer, also while the strip scrolls beneath it.
  private func follow(_ place: CGPoint) {
    guard var next = carry, !next.isLanding else { return }
    let pointer = place.y + scroller.offset - PagesSize.top
    let height = aspect(of: next.held).map { PageShape.height($0, at: size.thumb) } ?? 0
    next.top = pointer - next.grip
    let isUnder = actions != nil && place.y >= viewport && 0...size.strip ~= place.x
    next.isOverButton = isUnder && next.start != .staying && drop?.takes(place) == true
    next.isOverFoot = isUnder && !next.isOverButton
    next.place =
      if next.isOverButton {
        .staying
      } else if next.isOverFoot {
        next.start
      } else if place.y < 0 {
        // Over the pages: whoever goes there wants to have it first, however far the strip still has to scroll.
        .gap(0)
      } else if actions != nil, pointer >= next.stayingTop {
        .staying
      } else {
        .gap(layout.gap(at: next.top - next.shift + height / 2, lifted: indices(next)))
      }
    if next != carry { carry = next }
  }

  /// The pages have their place as soon as they are let go of. Only their picture still has to get there.
  ///
  /// - Parameter moves: False if the pages go back to where they were taken from.
  private func land(moves: Bool = true) {
    guard let held = carry, !held.isLanding else { return }
    guard let gap = (moves ? held.place : held.start).gap else { return landWhereTheyStay(held) }
    let landing = held.landing(at: layout.gapTop(lifted: indices(held), gap: gap), in: gap)
    // The others have made room already, so nothing may be seen to move for it.
    var still = Transaction()
    still.disablesAnimations = true
    if moves {
      withTransaction(still) {
        if held.start == .staying { actions?.onPutBack(held.held, gap) } else { onMove(landing.ids, gap) }
      }
    }
    withAnimation(theme.animation(.note), completionCriteria: .logicallyComplete) {
      carry = landing
    } completion: {
      // Picked up again before it landed: the new hand decides.
      guard carry == landing else { return }
      let end = { carry = nil }
      if landing.ids.count == 1 {
        withTransaction(still, end)
      } else {
        withAnimation(theme.animation(.note), end)
      }
    }
  }

  /// They fly on from the hand, and tilt on the way.
  private func landWhereTheyStay(_ held: Carry) {
    if held.start != .staying {
      // The last page can't go. The window says so, and it goes back.
      guard actions?.onHoldBack(held.ids) == true else { return land(moves: false) }
    }
    let lying = Lying(pages: pages, staying: staying)
    for id in held.ids {
      let below = top(id, in: lying) ?? held.top
      if let aspect = aspect(of: id) { fly(id, aspect, goesAway: true, above: held.top, below: below) }
    }
    withAnimation(theme.movement(.note)) { carry = nil }
  }

  private func dropDelegate() -> StripDrop {
    StripDrop(accepts: accepts, hold: hold) { y in
      incoming = y.map { layout.gap(at: $0 - PagesSize.top, lifted: []) }
      if incoming != nil { arrival = nil }
    } drop: { providers in
      // The gap stays until the pages are read, and they go into it.
      let gap = Arrival(index: incoming ?? pages.count, known: Set(pages.map(\.id)))
      let isTaken = onInsert(providers, gap.index) { close(gap) }
      (incoming, arrival) = (nil, isTaken ? gap : nil)
      return isTaken
    }
  }
}

private enum StripSpace: Hashable {
  case viewport, content
}

/// What can be seen of the strip, counted through the pages that are left out after the others.
@MainActor
@Observable
private final class StripSight {
  /// Whether the ring is round a page. Each row asks for its own, so that only two of them change with the page in view.
  @Observable
  final class Mark { fileprivate(set) var isCurrent = false }

  var seen = 0..<0
  @ObservationIgnored var current: PageItem.ID? {
    didSet {
      guard current != oldValue else { return }
      if let oldValue { marks[oldValue]?.isCurrent = false }
      if let current { marks[current]?.isCurrent = true }
    }
  }
  @ObservationIgnored private var marks: [PageItem.ID: Mark] = [:]
  /// Counts how often everything has come to rest after a change.
  fileprivate var rests = 0
  @ObservationIgnored private var changes = 0
  /// The pages that are shown, each in a row of its own, and all pages as they were then.
  @ObservationIgnored private var shown: [PageItem.ID: Int] = [:]
  @ObservationIgnored private var known: [PageItem.ID] = []
  @ObservationIgnored private var made = 0
  /// Pages can only be others in another edition of the strip.
  @ObservationIgnored private weak var edition: AnyObject?
  /// Pages that were shown before the last change. They are seen going to their places, however far those are.
  @ObservationIgnored private var leaving: Set<PageItem.ID> = []

  func mark(of id: PageItem.ID) -> Mark {
    if let known = marks[id] { return known }
    let mark = Mark()
    mark.isCurrent = id == current
    marks[id] = mark
    return mark
  }

  /// The rows that there have to be: what is seen, one more on both sides, and what is on its way out of sight.
  ///
  /// While somebody scrolls, a page that comes into sight takes the row of one that has gone. That is far quicker than
  /// making a new one. When the pages themselves change, each keeps its own, so that it can be seen moving.
  fileprivate func rows(of pages: [PageItem], in edition: AnyObject) -> [(row: Int, index: Int, page: PageItem)] {
    var isScrolled = true
    let end = min(max(seen.upperBound, 4) + 1, pages.count)
    let near = min(max(seen.lowerBound - 1, 0), end)..<end
    if edition !== self.edition, known.count != pages.count || !zip(known, pages).allSatisfy({ $0 == $1.id }) {
      known = pages.map(\.id)
      isScrolled = false
      leaving = Set(shown.keys)
      changes += 1
      DispatchQueue.main.asyncAfter(deadline: .now() + Motion.travel.seconds) { [weak self, changes] in
        guard let self, self.changes == changes, !leaving.isEmpty else { return }
        leaving = []
        rests += 1
      }
    }
    self.edition = edition
    var indices = near.isEmpty ? [] : Array(near)
    if !leaving.isEmpty { indices = pages.indices.filter { near.contains($0) || leaving.contains(pages[$0].id) } }
    let before = shown
    let ids = Set(indices.map { pages[$0].id })
    shown = before.filter { ids.contains($0.key) }
    marks = marks.filter { ids.contains($0.key) }
    var free = isScrolled ? before.filter { !ids.contains($0.key) }.map(\.value) : []
    return indices.map { index in
      let page = pages[index]
      if let row = shown[page.id] { return (row, index, page) }
      made += 1
      let row = free.popLast() ?? made
      shown[page.id] = row
      return (row, index, page)
    }
  }
}

/// The pages of the strip, each at its place. Only the rows near what is seen exist: a list that keeps every row it has
/// ever made gets slower the further somebody scrolls. All heights are known, so where a page lies is arithmetic.
private struct StripRows<Row: View>: View {
  let pages: [PageItem]
  let tops: [CGFloat]
  let sight: StripSight
  @ViewBuilder let row: (Int, PageItem) -> Row
  /// Another one each time the strip is worked out. As long as it is the same, a row that is there is as it should be.
  private let edition = Edition()

  private final class Edition {}

  init(pages: [PageItem], tops: [CGFloat], sight: StripSight, @ViewBuilder row: @escaping (Int, PageItem) -> Row) {
    (self.pages, self.tops, self.sight, self.row) = (pages, tops, sight, row)
  }

  var body: some View {
    _ = sight.rests
    return ZStack(alignment: .top) {
      ForEach(sight.rows(of: pages, in: edition), id: \.row) { _, index, page in
        Still(index: index, page: page, edition: edition, row: row)
          .equatable()
          // A page moves as one, with its number.
          .geometryGroup()
          .offset(y: tops[index])
          // New pages slide out from under the first of them.
          .zIndex(-Double(index))
          // Another page in the same row has nothing to do with the one before.
          .transaction(value: page.id) { ($0.animation, $0.disablesAnimations) = (nil, true) }
      }
    }
  }

  private struct Still: View, Equatable {
    let index: Int
    let page: PageItem
    let edition: Edition
    let row: (Int, PageItem) -> Row

    nonisolated static func == (a: Still, b: Still) -> Bool {
      MainActor.assumeIsolated { a.edition === b.edition && a.index == b.index && a.page.id == b.page.id }
    }
    var body: some View { row(index, page) }
  }
}

/// One page in the strip, which knows by itself whether it is the one that is open.
private struct StripThumb: View {
  struct Action {
    let name: String
    let perform: () -> Void
  }

  let page: PageItem
  let size: PagesSize
  let mark: StripSight.Mark
  let picture: @MainActor (PageItem.ID) -> PageImages
  let selection: Set<PageItem.ID>
  let hasFocus: Bool
  let isKeyed: Bool
  let isCarrying: Bool
  let numberHeight: CGFloat
  let actions: [Action]
  let onClick: () -> Void
  let onOpen: () -> Void
  let signs: () -> [PageSigns.Sign]

  /// The page that the pointer is on. The row may have another one by now.
  @State private var hovered: PageItem.ID?

  var body: some View {
    let words = Words.current.pages
    let isHovered = hovered == page.id
    let isCurrent = mark.isCurrent
    let isSelected = selection.contains(page.id)
    let images = page.image.map { PageImages(sharp: $0) } ?? picture(page.id)
    let isShown = !isCarrying && (isHovered || hasFocus && isKeyed && isCurrent)
    let signs = isShown ? signs() : []
    PageThumb(
      page: page, images: images, width: size.thumb, isCurrent: isCurrent, isSelected: isSelected,
      isHovered: isHovered && !isCarrying,
      hasFocus: hasFocus && isCurrent, numberHeight: numberHeight
    )
    .equatable()
    .onTapGesture(perform: onClick)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(words.page(page.number))
    .accessibilityValue(
      [isCurrent ? words.current : nil, images.sharp == nil ? words.drawing : nil].compactMap { $0 }
        .joined(separator: ", ")
    )
    .accessibilityAddTraits(isSelected || isCurrent ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction(.default, onOpen)
    .modifier(Spoken(actions: actions))
    .signs(!signs.isEmpty, on: CGSize(width: size.thumb, height: page.height(at: size.thumb)), size: size) { signs }
    .onHover { hovered = $0 ? page.id : nil }
  }
}

/// What VoiceOver offers. Each is an action by itself: a list of buttons takes longer to make than the rest of the row.
private struct Spoken: ViewModifier {
  let actions: [StripThumb.Action]

  func body(content: Content) -> some View {
    let moves = content.action(actions[0]).action(actions[1])
    if actions.count == 5 { moves.action(actions[2]).action(actions[3]).action(actions[4]) } else { moves }
  }
}

extension View {
  fileprivate func action(_ action: StripThumb.Action) -> some View {
    accessibilityAction(named: Text(action.name), action.perform)
  }
}

/// Remembers when the open page changed last.
@MainActor
private final class Follow {
  private var last = ContinuousClock.now - .seconds(10)
  /// Which page the strip was sent to last, and whether it hasn't even begun to go there.
  var goal: Int?
  var isToGo = false

  /// Whether the one before was long enough ago for the strip to have come to rest.
  func isCalm() -> Bool {
    defer { last = .now }
    return ContinuousClock.now - last > .seconds(Motion.travel.seconds * 1.5)
  }
}

/// Follows the page that is open, also to another place among the pages, without the whole strip being worked out again
/// for it.
private struct CurrentPage: View {
  struct Place: Equatable {
    var id: PageItem.ID?
    var index: Int?
  }

  let now: @MainActor () -> PageItem.ID?
  let pages: [PageItem]
  let onChange: (Place, Place) -> Void

  var body: some View {
    let id = now()
    Color.clear
      .onChange(of: Place(id: id, index: id.flatMap { id in pages.firstIndex { $0.id == id } }), initial: true) {
        onChange($0, $1)
      }
  }
}

/// The place in the strip where something will land.
private struct GapPlace: View {
  let size: CGSize

  var body: some View {
    Rectangle()
      .fill(Palette.sage.opacity(0.12).color)
      .overlay { Rectangle().strokeBorder(Palette.sage.opacity(0.55).color, lineWidth: 1) }
      .frame(width: size.width, height: max(size.height, 8))
      .accessibilityHidden(true)
  }
}

/// The pages in hand: the held one on top, and the edges of up to two more.
package struct CarriedPages: View {
  private let images: PageImages
  private let size: CGSize
  private let count: Int
  private let isLanding: Bool
  @Themed private var theme

  package init(images: PageImages, size: CGSize, count: Int, isLanding: Bool) {
    (self.images, self.size, self.count, self.isLanding) = (images, size, count, isLanding)
  }

  package var body: some View {
    ZStack {
      ForEach(Array((1..<max(min(count, 3), 1)).reversed()), id: \.self) { depth in
        Color.white
          .overlay { Palette.desk.opacity(0.12 * Double(depth)).color }
          .casting(CastShadow.thumb)
          .offset(x: isLanding ? 0 : CGFloat(depth) * 4, y: isLanding ? 0 : CGFloat(depth) * 4)
      }
      ThumbPaper(images: images)
        .casting(isLanding ? CastShadow.thumb : CastShadow.lifted)
    }
    .frame(width: size.width, height: size.height)
    .overlay(alignment: .topTrailing) {
      if count > 1 {
        Text(String(count))
          .font(theme.font(.numberCurrent).monospacedDigit())
          .foregroundStyle(Palette.ink.color)
          .padding(.horizontal, 6)
          .frame(minWidth: 20, minHeight: 20)
          .background(Palette.cream.color, in: Capsule())
          .casting([CastShadow(y: 1, blur: 4, strength: 0.4)], from: Capsule())
          .offset(x: 9, y: -9)
          .opacity(isLanding ? 0 : 1)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Whether files were let go of already. SwiftUI says once more where they are after it has handed them over, and nobody
/// would take back what opens for them then.
@MainActor
package final class DropHold {
  package var isOver = false
  package init() {}
}

private struct StripDrop: DropDelegate {
  let accepts: [UTType]
  let hold: DropHold
  /// The pointer's place in the list, or nil when it has left.
  let move: (CGFloat?) -> Void
  let drop: ([NSItemProvider]) -> Bool

  func validateDrop(info: DropInfo) -> Bool { !accepts.isEmpty && info.hasItemsConforming(to: accepts) }
  func dropEntered(info: DropInfo) {
    hold.isOver = false
    move(info.location.y)
  }

  func dropExited(info: DropInfo) { move(nil) }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    if !hold.isOver { move(info.location.y) }
    return DropProposal(operation: .copy)
  }

  func performDrop(info: DropInfo) -> Bool {
    hold.isOver = true
    return drop(info.itemProviders(for: accepts))
  }
}
