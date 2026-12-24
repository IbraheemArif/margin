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
  /// Only the two pages it is about ask for it, so that scrolling through hundreds doesn't go through all of them.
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
  /// The first of the pages that arrived last. The others slide out from under it.
  @State private var opening: PageItem.ID?
  @State private var hold = DropHold()
  /// New pages that lie further down than anybody can see. They follow once the others have made room.
  @State private var following: Set<PageItem.ID> = []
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
    var isLanding = false

    func landing(at top: CGFloat, in gap: Int) -> Carry {
      var landing = self
      (landing.place, landing.top, landing.isLanding) = (.gap(gap), top, true)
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
  ///   - onCarryOut: Pages were carried off the strip, to a place that is measured from its top left. Return true to
  ///     take them over, for a drag to another app.
  ///   - menu: The context menu for the pages it is opened on.
  public init(
    pages: [PageItem], staying: [StayingPage] = [], size: PagesSize = .usual,
    current: @escaping @MainActor () -> PageItem.ID?, selection: Binding<Set<PageItem.ID>>,
    picture: @escaping @MainActor (PageItem.ID) -> PageImages = { _ in PageImages() }, accepts: [UTType] = [],
    onSee: @escaping (Range<Int>) -> Void = { _ in },
    onGo: @escaping (PageItem.ID) -> Void, onMove: @escaping (Set<PageItem.ID>, _ gap: Int) -> Void,
    onInsert: @escaping Insert = { _, _, _ in false }, actions: PageActions? = nil,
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
    // As long as nobody has seen the new pages, they take no more room than the gap that they go to.
    let folded = foldedPages
    let gap = if let carry { carry.place.gap } else { incoming ?? (folded == nil ? arrival?.index : nil) }
    let isMakingRoom = carry != nil || gap != nil
    let layout = layout
    let lifted = carry.map(indices) ?? []
    let room = room
    let first = folded.map { pages[$0.lowerBound].id } ?? opening
    let offsets = isMakingRoom ? layout.offsets(lifted: lifted, gap: gap ?? 0, room: gap == nil ? nil : room) : []
    // What comes from elsewhere has no place in the list yet.
    let extra = gap != nil && lifted.isEmpty ? room + PagesSize.spacing : 0
    let flying = Set(flights.map(\.id))

    ScrollViewReader { proxy in
      ScrollView(.vertical) {
        VStack(spacing: 0) {
          // Each has the space under it in its own row, so that a row can open from nothing.
          LazyVStack(spacing: 0) {
            ForEach(rows(folded), id: \.element.id) { index, page in
              let isFolded = folded?.contains(index) == true
              thumb(page, index: index)
                .opacity(lifted.contains(index) || flying.contains(page.id) || isFolded ? 0 : 1)
                .animation(theme.animation(.press), value: isFolded)
                .accessibilityHidden(flying.contains(page.id))
                .offset(y: isMakingRoom ? offsets[index] : 0)
                .zIndex(-Double(index))
                .modifier(
                  RowOfStrip(
                    openness: isFolded ? 0 : 1, height: layout.heights[index] + PagesSize.spacing,
                    room: room + PagesSize.spacing, isFirst: page.id == first))
            }
          }
          .background(alignment: .top) {
            if let place = gap ?? folded?.lowerBound {
              GapPlace(size: CGSize(width: size.thumb, height: room - PagesSize.overNumber - numberHeight))
                .offset(y: layout.gapTop(lifted: lifted, gap: place))
                .transition(.opacity)
            }
          }
          .padding(.bottom, extra)
          if let onAddBlank { AddPlace(size: size, onBlank: onAddBlank, onFiles: onAddFiles) }
          if let actions {
            stayingPlace(actions, flying).padding(.top, (onAddBlank == nil ? 0 : PagesSize.spacing) + 4)
          }
        }
        // The new pages have come into their gap, and nothing has moved yet.
        .transaction { if folded != nil { ($0.animation, $0.disablesAnimations) = (nil, true) } }
        .onGeometryChange(for: Range<Int>.self) {
          [inSight = InSight(layout, stayingLayout(of: staying), stayingTop), viewport] in
          let top = -$0.frame(in: .named(StripSpace.viewport)).minY
          return inSight.pages(from: top, to: top + viewport)
        } action: {
          onSee($0)
        }
        .coordinateSpace(.named(StripSpace.content))
        .overlay(alignment: .top) { inTheAir }
        .animation(theme.movement(.note), value: [pages.count, staying.count])
        .padding(.top, PagesSize.top)
        .padding(.bottom, onAddBlank == nil && actions == nil ? 0 : PagesSize.spacing)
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
      .background {
        CurrentPage(now: now, order: pages.map(\.id)) { old, new in
          guard let id = new.id, carry == nil else { return }
          // Whoever has scrolled away from the page stays there when only its place changes.
          if old.id == new.id, !isInView(old.index) { return }
          // Scrolls only as far as it must, and not at all when the page is in view. Over a long way, or while one
          // page follows the other quickly, gliding would only be a blur, so then it goes there at once.
          let isCalm = follow.isCalm()
          withAnimation(isCalm && isNear(old, new) ? theme.movement(.travel) : nil) { proxy.scrollTo(id) }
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
      // They have to lie there before they can slide out: what comes and moves at once is only seen at the end of its way.
      if folded != nil { DispatchQueue.main.async { unfold() } }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.pages.pages)
  }

  // MARK: One page

  private func thumb(_ page: PageItem, index: Int) -> some View {
    StripThumb(
      page: page, size: size, now: now, picture: picture, selection: selection, hasFocus: isFocused,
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
      sign(.delete, words.deleteThese(ids.count), isEnabled: isSome) { actions.onDelete(ids) },
    ]
  }

  private func isNear(_ old: CurrentPage.Place, _ new: CurrentPage.Place) -> Bool {
    guard let from = old.index, let to = new.index else { return false }
    return abs(from - to) < 4
  }

  private func isInView(_ index: Int?) -> Bool {
    let layout = layout
    guard let index, layout.heights.indices.contains(index) else { return false }
    let top = layout.tops[index] + PagesSize.top - scroller.offset
    return top + layout.heights[index] > 0 && top < viewport
  }

  // MARK: Pages that arrive

  /// The pages that have come for the gap that is kept, until the strip opens for them.
  private var foldedPages: Range<Int>? {
    guard let arrival, let first = pages.firstIndex(where: { !arrival.known.contains($0.id) }) else { return nil }
    return first..<(pages[first...].firstIndex { arrival.known.contains($0.id) } ?? pages.count)
  }

  /// Of the new ones only as many as fill the strip. The others would all be made at once while they take no room.
  private func front(of folded: Range<Int>) -> Range<Int> {
    var height: CGFloat = 0
    let end = folded.first { index in
      height += pages[index].height(at: size.thumb)
      return height > viewport
    }
    return folded.lowerBound..<(end.map { $0 + 1 } ?? folded.upperBound)
  }

  private func rows(_ folded: Range<Int>?) -> [(offset: Int, element: PageItem)] {
    let all = Array(pages.enumerated())
    if let folded {
      let front = front(of: folded)
      return all.filter { !folded.contains($0.offset) || front.contains($0.offset) }
    }
    return following.isEmpty ? all : all.filter { !following.contains($0.element.id) }
  }

  /// The pages slide from where they were dropped to their places, and the strip closes round them.
  private func unfold() {
    guard let folded = foldedPages else { return }
    let movement = theme.movement(.note)
    let later = movement == nil ? [] : Set(pages[front(of: folded).upperBound..<folded.upperBound].map(\.id))
    opening = pages[folded.lowerBound].id
    withAnimation(movement, completionCriteria: .logicallyComplete) {
      (arrival, following) = (nil, later)
    } completion: {
      guard !later.isEmpty, following == later else { return }
      var still = Transaction()
      still.disablesAnimations = true
      withTransaction(still) { following = [] }
    }
  }

  /// Nothing came for a gap, or nothing more will. It closes unless pages are on their way into it already.
  private func close(_ gap: Arrival) {
    Task {
      try? await Task.sleep(for: .milliseconds(50))
      if arrival == gap { withAnimation(theme.movement(.note)) { arrival = nil } }
    }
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
    let place =
      layout.total + (onAddBlank == nil ? 0 : PagesSize.spacing + size.add) + PagesSize.spacing + 4
    return place + stayingLayout(of: lying.staying).tops[index]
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
        if let carry, carry.start != .staying, !strip.contains(value.location), onCarryOut(carry.ids, value.location) {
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
        follow(value.location.y)
        scroller.follow(value.location.y, height: viewport) { follow(value.location.y) }
      }
      .onEnded { value in
        scroller.stop()
        defer { isLetGo = false }
        guard !isLetGo, let carry else { return }
        follow(value.location.y)
        if hypot(value.translation.width, value.translation.height) < 10, self.carry?.place == carry.start {
          // The hand shook a little during a click.
          self.carry = nil
          if carry.start == .staying { opened = carry.held } else { click(carry.held) }
        } else {
          land()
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
    if let index = zip(layout.tops, layout.heights).enumerated().first(where: {
      y >= $1.0 - PagesSize.spacing / 2 && y <= $1.0 + $1.1 + PagesSize.spacing / 2
    })?.offset {
      let (page, top) = (pages[index], layout.tops[index])
      guard !isOnSigns(3, page.aspect, from: top) else { return nil }
      let ids = targets(page.id)
      let gap = Place.gap(pages[..<index].count { !ids.contains($0.id) })
      return Carry(
        ids: ids, held: page.id, images: images(of: page.id), grip: y - top, top: top, place: gap, start: gap,
        stayingTop: stayingTop)
    }
    let below = stayingLayout(of: staying)
    for (page, top) in zip(staying, below.tops.map({ $0 + stayingTop })) {
      guard y >= top, y <= top + PageShape.height(page.aspect, at: size.thumb) else { continue }
      guard !isOnSigns(2, page.aspect, from: top) else { return nil }
      return Carry(
        ids: [page.id], held: page.id, images: images(of: page.id), grip: y - top, top: top, place: .staying,
        start: .staying,
        stayingTop: stayingTop)
    }
    return nil
  }

  /// Keeps the held page under the pointer, also while the strip scrolls beneath it.
  private func follow(_ y: CGFloat) {
    guard var next = carry, !next.isLanding else { return }
    let pointer = y + scroller.offset - PagesSize.top
    let height = aspect(of: next.held).map { PageShape.height($0, at: size.thumb) } ?? 0
    next.top = pointer - next.grip
    next.place =
      actions != nil && pointer >= next.stayingTop
      ? .staying : .gap(layout.gap(at: next.top + height / 2, lifted: indices(next)))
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

/// The room that a page has in the strip. Pages that came together begin in one gap, under the first of them, and slide out
/// from there while their rows open. Both are worked out from one number, or one would run ahead of the other.
private struct RowOfStrip: ViewModifier, Animatable {
  var openness: CGFloat
  /// Of the page with its number and the space under it.
  let height: CGFloat
  /// The same of the gap.
  let room: CGFloat
  let isFirst: Bool

  nonisolated var animatableData: CGFloat {
    get { openness }
    set { openness = newValue }
  }

  func body(content: Content) -> some View {
    let folded = isFirst ? room : 0
    content
      .offset(y: isFirst ? 0 : -room * (1 - openness))
      .frame(height: folded + (height - folded) * openness, alignment: .top)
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
  let now: @MainActor () -> PageItem.ID?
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

  @State private var isHovered = false

  var body: some View {
    let words = Words.current.pages
    let isCurrent = page.id == now()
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
    .accessibilityActions { ForEach(actions, id: \.name) { Button($0.name, action: $0.perform) } }
    .signs(!signs.isEmpty, on: CGSize(width: size.thumb, height: page.height(at: size.thumb)), size: size) { signs }
    .onHover { isHovered = $0 }
  }
}

/// Remembers when the open page changed last.
@MainActor
private final class Follow {
  private var last = ContinuousClock.now - .seconds(10)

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
  let order: [PageItem.ID]
  let onChange: (Place, Place) -> Void

  var body: some View {
    let id = now()
    Color.clear.onChange(of: Place(id: id, index: id.flatMap { order.firstIndex(of: $0) })) { onChange($0, $1) }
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
