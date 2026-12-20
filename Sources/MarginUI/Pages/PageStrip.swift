import SwiftUI
import UniformTypeIdentifiers

/// The pages, lying on the desk. A click goes to one. They can be chosen, carried to another place, and joined by files
/// from outside.
public struct PageStrip<Menu: View>: View {
  private let pages: [PageItem]
  /// Only the two pages it is about ask for it, so that scrolling through hundreds doesn't go through all of them.
  private let now: @MainActor () -> PageItem.ID?
  /// Each page asks for its own picture, for the same reason.
  private let picture: @MainActor (PageItem.ID) -> Image?
  @Binding private var selection: Set<PageItem.ID>
  private let accepts: [UTType]
  private let onGo: (PageItem.ID) -> Void
  private let onMove: (Set<PageItem.ID>, _ gap: Int) -> Void
  private let onInsert: ([NSItemProvider], _ index: Int) -> Bool
  private let onRemove: (Set<PageItem.ID>) -> Void
  private let onAddBlank: (() -> Void)?
  private let onAddFiles: () -> Void
  private let onCarryOut: (Set<PageItem.ID>, CGPoint) -> Bool
  private let menu: (Set<PageItem.ID>) -> Menu

  @Themed private var theme
  @State private var carry: Carry?
  /// The pages in hand were handed on or went back, and the rest of this drag does nothing.
  @State private var isLetGo = false
  @State private var incoming: Int?
  /// Where choosing pages began.
  @State private var anchor: PageItem.ID?
  @State private var scroller = EdgeScroller()
  @State private var follow = Follow()
  @State private var viewport: CGFloat = 0
  @FocusState private var isFocused: Bool

  /// The pages in hand.
  struct Carry: Equatable {
    var ids: Set<PageItem.ID>
    var held: PageItem.ID
    /// From the pointer up to the top of the held page.
    var grip: CGFloat
    var top: CGFloat
    var gap: Int
    /// The gap they were taken from.
    var start: Int
    var isLanding = false

    func landing(in gap: Int, at top: CGFloat) -> Carry {
      var landing = self
      (landing.gap, landing.top, landing.isLanding) = (gap, top, true)
      return landing
    }
  }

  /// - Parameters:
  ///   - current: The page that is open. It is asked for wherever it is shown, so it should read something observable.
  ///   - picture: For pages that come without one.
  ///   - accepts: The kinds of file that may be dropped between pages. None turns dropping off.
  ///   - onMove: The pages to move, and the gap they go to, counted among the pages that stay. It is called as soon as
  ///     they are let go of. Reorder the pages before returning, so nothing jumps.
  ///   - onInsert: What was dropped, and the index the new pages start at. Return false to refuse.
  ///   - onRemove: Delete was pressed. The app holds the pages back.
  ///   - onCarryOut: Pages were carried off the strip, to a place that is measured from its top left. Return true to
  ///     take them over, for a drag to another app.
  ///   - menu: The context menu for the pages it is opened on.
  public init(
    pages: [PageItem], current: @escaping @MainActor () -> PageItem.ID?, selection: Binding<Set<PageItem.ID>>,
    picture: @escaping @MainActor (PageItem.ID) -> Image? = { _ in nil }, accepts: [UTType] = [],
    onGo: @escaping (PageItem.ID) -> Void, onMove: @escaping (Set<PageItem.ID>, _ gap: Int) -> Void,
    onInsert: @escaping ([NSItemProvider], _ index: Int) -> Bool = { _, _ in false },
    onRemove: @escaping (Set<PageItem.ID>) -> Void = { _ in },
    onAddBlank: (() -> Void)? = nil, onAddFiles: @escaping () -> Void = {},
    onCarryOut: @escaping (Set<PageItem.ID>, CGPoint) -> Bool = { _, _ in false },
    @ViewBuilder menu: @escaping (Set<PageItem.ID>) -> Menu
  ) {
    self.pages = pages
    now = current
    self.picture = picture
    _selection = selection
    self.accepts = accepts
    self.onGo = onGo
    self.onMove = onMove
    self.onInsert = onInsert
    self.onRemove = onRemove
    self.onAddBlank = onAddBlank
    self.onAddFiles = onAddFiles
    self.onCarryOut = onCarryOut
    self.menu = menu
  }

  /// The same for a page that is known already.
  public init(
    pages: [PageItem], current: PageItem.ID?, selection: Binding<Set<PageItem.ID>>, accepts: [UTType] = [],
    onGo: @escaping (PageItem.ID) -> Void, onMove: @escaping (Set<PageItem.ID>, _ gap: Int) -> Void,
    onInsert: @escaping ([NSItemProvider], _ index: Int) -> Bool = { _, _ in false },
    onRemove: @escaping (Set<PageItem.ID>) -> Void = { _ in },
    onCarryOut: @escaping (Set<PageItem.ID>, CGPoint) -> Bool = { _, _ in false },
    @ViewBuilder menu: @escaping (Set<PageItem.ID>) -> Menu
  ) {
    self.init(
      pages: pages, current: { current }, selection: selection, accepts: accepts, onGo: onGo, onMove: onMove,
      onInsert: onInsert, onRemove: onRemove, onCarryOut: onCarryOut, menu: menu)
  }

  private var current: PageItem.ID? { now() }

  /// Starts with pages in hand, for the gallery.
  package func carrying(_ ids: Set<PageItem.ID>, held: PageItem.ID, top: CGFloat, gap: Int) -> PageStrip {
    var strip = self
    strip._carry = State(initialValue: Carry(ids: ids, held: held, grip: 0, top: top, gap: gap, start: gap))
    return strip
  }

  public var body: some View {
    let gap = carry?.gap ?? incoming
    // Hundreds of pages are only measured while something is being carried over them.
    let isMakingRoom = gap != nil
    let layout = isMakingRoom ? self.layout : PageStripLayout(heights: [], spacing: 0)
    let lifted = carry.map(indices) ?? []
    let room = isMakingRoom ? room(layout: layout) : 0
    let offsets = isMakingRoom ? layout.offsets(lifted: lifted, gap: gap ?? 0, room: room) : []

    ScrollViewReader { proxy in
      ScrollView(.vertical) {
        LazyVStack(spacing: Measure.thumbSpacing) {
          ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
            thumb(page, index: index)
              .opacity(lifted.contains(index) ? 0 : 1)
              .offset(y: isMakingRoom ? offsets[index] : 0)
              .id(page.id)
          }
        }
        .background(alignment: .top) {
          if let gap {
            GapPlace(height: room - 7 - numberHeight)
              .offset(y: layout.gapTop(lifted: lifted, gap: gap))
              .transition(.opacity)
          }
        }
        .overlay(alignment: .top) {
          if let carry, let held = pages.first(where: { $0.id == carry.held }) {
            CarriedPages(
              image: held.image ?? picture(held.id), aspect: held.aspect, height: held.height,
              count: carry.ids.count, isLanding: carry.isLanding
            )
            .offset(y: carry.top)
          }
        }
        .padding(.bottom, onAddBlank == nil ? 0 : AddPlace.height + Measure.thumbSpacing)
        .overlay(alignment: .bottom) {
          if let onAddBlank, carry == nil { AddPlace(onBlank: onAddBlank, onFiles: onAddFiles) }
        }
        .padding(.vertical, Measure.stripTop)
        .frame(width: Measure.strip)
        // With a mouse there may be a bar at the right all the time. It has the room beside the pages, which stay where
        // they are whether it is there or not.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: viewport, alignment: .topLeading)
        .background { EdgeScrollerView(scroller: scroller) }
        .contentShape(Rectangle())
        // Beside the pages it lets go of the chosen ones.
        .onTapGesture {
          isFocused = true
          selection = []
        }
        .gesture(carrying)
        .onDrop(of: accepts, delegate: dropDelegate())
        .animation(theme.movement(.note), value: gap)
        .animation(theme.animation(.hover), value: gap == nil)
      }
      .scrollIndicators(.automatic)
      .coordinateSpace(.named(Space.viewport))
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        viewport = $0
      }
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
    .frame(width: Measure.strip)
    .focusable()
    .focused($isFocused)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat], action: press)
    .onDeleteCommand { if !chosen.isEmpty { onRemove(chosen) } }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.pages.pages)
  }

  private enum Space: Hashable {
    case viewport
  }

  // MARK: One page

  private func thumb(_ page: PageItem, index: Int) -> some View {
    let words = Words.current.pages
    return StripThumb(
      page: page, now: now, picture: picture, selection: selection, hasFocus: isFocused, numberHeight: numberHeight
    )
    .onTapGesture { click(page.id) }
    .contextMenu { menu(targets(page.id)) }
    .accessibilityAction { onGo(page.id) }
    .accessibilityAction(named: words.moveUp) { nudge([page.id], by: -1) }
    .accessibilityAction(named: words.moveDown) { nudge([page.id], by: 1) }
  }

  private func isNear(_ old: CurrentPage.Place, _ new: CurrentPage.Place) -> Bool {
    guard let from = old.index, let to = new.index else { return false }
    return abs(from - to) < 4
  }

  private func isInView(_ index: Int?) -> Bool {
    let layout = layout
    guard let index, layout.heights.indices.contains(index) else { return false }
    let top = layout.tops[index] + Measure.stripTop - scroller.offset
    return top + layout.heights[index] > 0 && top < viewport
  }

  private var numberHeight: CGFloat { theme.line(15) }

  private var layout: PageStripLayout {
    PageStripLayout(heights: pages.map { $0.height + 7 + numberHeight }, spacing: Measure.thumbSpacing)
  }

  /// One page's height, and a little more for each page under it. The whole height of ten pages would push
  /// everything else out of sight.
  private func room(layout: PageStripLayout) -> CGFloat {
    let held = carry.flatMap { carry in pages.firstIndex { $0.id == carry.held } }.map { layout.heights[$0] }
    let extra = min(CGFloat((carry?.ids.count ?? 1) - 1), 3) * 12
    return (held ?? (Measure.thumb * 792 / 612).rounded() + 7 + numberHeight) + extra
  }

  private func indices(_ carry: Carry) -> Set<Int> {
    Set(pages.indices.filter { carry.ids.contains(pages[$0].id) })
  }

  /// What a command acts on: the chosen pages, or the one that is open.
  private var chosen: Set<PageItem.ID> {
    selection.isEmpty ? Set([current].compactMap { $0 }) : selection
  }

  private func targets(_ id: PageItem.ID) -> Set<PageItem.ID> {
    selection.contains(id) ? selection : [id]
  }

  // MARK: Clicks and keys

  private func click(_ id: PageItem.ID) {
    isFocused = true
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
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Space.viewport))
      .onChanged { value in
        guard !isLetGo else { return }
        let strip = CGRect(x: 0, y: 0, width: Measure.strip + 24, height: viewport)
        if let ids = carry?.ids, !strip.contains(value.location), onCarryOut(ids, value.location) {
          isLetGo = true
          scroller.stop()
          withAnimation(theme.animation(.note)) { carry = nil }
          return
        }
        let layout = self.layout
        if carry == nil || carry?.isLanding == true {
          guard let index = index(at: value.startLocation) else {
            isLetGo = true
            return
          }
          let page = pages[index]
          // Escape is for the pages in hand now.
          isFocused = true
          let top = value.startLocation.y + scroller.offset - Measure.stripTop
          let gap = pages[..<index].count { !targets(page.id).contains($0.id) }
          carry = Carry(
            ids: targets(page.id), held: page.id, grip: top - layout.tops[index], top: layout.tops[index], gap: gap,
            start: gap)
        }
        follow(value.location.y)
        scroller.follow(value.location.y, height: viewport) { follow(value.location.y) }
      }
      .onEnded { value in
        scroller.stop()
        defer { isLetGo = false }
        guard !isLetGo, let held = carry?.held else { return }
        follow(value.location.y)
        if hypot(value.translation.width, value.translation.height) < 10, carry?.gap == carry?.start {
          // The hand shook a little during a click.
          carry = nil
          click(held)
        } else {
          land()
        }
      }
  }

  /// The page under a place in the window of the strip. Nil beside them.
  private func index(at place: CGPoint) -> Int? {
    let layout = layout
    let y = place.y + scroller.offset - Measure.stripTop
    guard abs(place.x - Measure.strip / 2) <= Measure.thumb / 2 + 8 else { return nil }
    return zip(layout.tops, layout.heights).enumerated().first { y >= $1.0 - 8 && y <= $1.0 + $1.1 + 8 }?.offset
  }

  /// Keeps the held page under the pointer, also while the strip scrolls beneath it.
  private func follow(_ y: CGFloat) {
    guard var next = carry, !next.isLanding else { return }
    let layout = self.layout
    let held = pages.first { $0.id == next.held }?.height ?? 0
    next.top = y + scroller.offset - Measure.stripTop - next.grip
    next.gap = layout.gap(at: next.top + held / 2, lifted: indices(next))
    if next != carry { carry = next }
  }

  /// The pages have their place as soon as they are let go of. Only their picture still has to get there.
  ///
  /// - Parameter moves: False if the pages go back to where they were taken from.
  private func land(moves: Bool = true) {
    guard let held = carry, !held.isLanding else { return }
    let gap = moves ? held.gap : held.start
    let landing = held.landing(in: gap, at: layout.gapTop(lifted: indices(held), gap: gap))
    // The others have made room already, so nothing may be seen to move for it.
    var still = Transaction()
    still.disablesAnimations = true
    if moves { withTransaction(still) { onMove(landing.ids, landing.gap) } }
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

  private func dropDelegate() -> StripDrop {
    StripDrop(accepts: accepts) { y in
      incoming = y.map { layout.gap(at: $0 - Measure.stripTop, lifted: []) }
    } drop: { providers in
      let index = incoming ?? pages.count
      var still = Transaction()
      still.disablesAnimations = true
      return withTransaction(still) {
        incoming = nil
        return onInsert(providers, index)
      }
    }
  }
}

/// One page in the strip, which knows by itself whether it is the one that is open.
private struct StripThumb: View {
  let page: PageItem
  let now: @MainActor () -> PageItem.ID?
  let picture: @MainActor (PageItem.ID) -> Image?
  let selection: Set<PageItem.ID>
  let hasFocus: Bool
  let numberHeight: CGFloat

  var body: some View {
    let words = Words.current.pages
    let current = now()
    let isCurrent = page.id == current
    let isSelected = selection.contains(page.id)
    let page = page.image == nil ? page.with(picture(page.id)) : page
    PageThumb(
      page: page, isCurrent: isCurrent, isSelected: isSelected, hasFocus: hasFocus && isCurrent,
      numberHeight: numberHeight
    )
    .equatable()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(words.page(page.number))
    .accessibilityValue(
      [isCurrent ? words.current : nil, page.image == nil ? words.drawing : nil].compactMap { $0 }
        .joined(separator: ", ")
    )
    .accessibilityAddTraits(isSelected || isCurrent ? [.isButton, .isSelected] : .isButton)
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
  let height: CGFloat

  var body: some View {
    Rectangle()
      .fill(Palette.sage.opacity(0.12).color)
      .overlay { Rectangle().strokeBorder(Palette.sage.opacity(0.55).color, lineWidth: 1) }
      .frame(width: Measure.thumb, height: max(height, 8))
      .accessibilityHidden(true)
  }
}

/// The pages in hand: the held one on top, and the edges of up to two more.
package struct CarriedPages: View {
  private let image: Image?
  private let aspect: CGFloat
  private let height: CGFloat
  private let count: Int
  private let isLanding: Bool
  @Themed private var theme

  /// - Parameter aspect: Of all that is on the picture, which is seen from its top left corner.
  package init(image: Image?, aspect: CGFloat, height: CGFloat, count: Int, isLanding: Bool) {
    (self.image, self.aspect, self.height, self.count, self.isLanding) = (image, aspect, height, count, isLanding)
  }

  package var body: some View {
    ZStack {
      ForEach(Array((1..<max(min(count, 3), 1)).reversed()), id: \.self) { depth in
        Color.white
          .overlay { Palette.desk.opacity(0.12 * Double(depth)).color }
          .casting(CastShadow.thumb)
          .offset(x: isLanding ? 0 : CGFloat(depth) * 4, y: isLanding ? 0 : CGFloat(depth) * 4)
      }
      PagePicture(
        image: image, whole: PageShape.whole(aspect, filling: CGSize(width: Measure.thumb, height: height))
      )
      .casting(isLanding ? CastShadow.thumb : CastShadow.lifted)
    }
    .frame(width: Measure.thumb, height: height)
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

private struct StripDrop: DropDelegate {
  let accepts: [UTType]
  /// The pointer's place in the list, or nil when it has left.
  let move: (CGFloat?) -> Void
  let drop: ([NSItemProvider]) -> Bool

  func validateDrop(info: DropInfo) -> Bool { !accepts.isEmpty && info.hasItemsConforming(to: accepts) }
  func dropEntered(info: DropInfo) { move(info.location.y) }
  func dropExited(info: DropInfo) { move(nil) }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    move(info.location.y)
    return DropProposal(operation: .copy)
  }

  func performDrop(info: DropInfo) -> Bool { drop(info.itemProviders(for: accepts)) }
}
