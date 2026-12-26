import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// All pages at a glance, over the whole window: to find one, to put them in another order, and to pick some for a PDF of
/// their own. Then they have a question over them and the answer under them, and a click is the answer.
struct GridPart: View {
  let model: DocumentModel
  let pictures: PagePictures
  /// How high what stands over the pages is, or 0 while they are closed. Messages lie under it.
  var onHead: (CGFloat) -> Void = { _ in }

  /// How wide a page is at least, and at most.
  private var widths: ClosedRange<CGFloat> { isLarge ? 230...300 : 168...220 }
  static let gap: CGFloat = 26
  /// Over the first row.
  private static let top: CGFloat = 28
  @Themed private var theme
  @State private var width: CGFloat = 0
  @State private var viewport = CGSize.zero
  @State private var carry = GridCarry()
  @State private var places = GridPlaces()
  @State private var sweep = GridSweep()
  @State private var hold = DropHold()
  @State private var scroller = EdgeScroller()
  /// A double click on a page picks it. Its second half would let go of it again.
  @State private var doublePress = DoublePress()
  /// How far the pages were scrolled when a last look for some of them came beside them.
  @State private var offsetBeforeLook: CGFloat?
  @FocusState private var isFocused: Bool

  private var columns: Int { places.layout(of: model.gridPages, width: width, widths: widths).columns }

  var body: some View {
    ZStack {
      if model.gridIsOpen {
        VStack(spacing: 0) {
          VStack(spacing: 0) { if model.picking != nil { head } else { AllPagesHead(model: model, isLarge: isLarge) } }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: onHead)
            .onDisappear { onHead(0) }
          pages
          if model.picking != nil {
            foot
          } else {
            AllPagesFoot(model: model, isLarge: isLarge, onPress: { isFocused = true })
          }
        }
        .background(Palette.desk.color)
        .answersToPointer()
        .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.pages.pages)
    .animation(.easeOut(duration: 0.18), value: model.gridIsOpen)
    .environment(\.colorScheme, .dark)
  }

  // MARK: Picking

  private var isLarge: Bool { model.pagesSize == .large }

  private var head: some View {
    PickHead(
      text: Binding {
        model.pickedNumbers
      } set: {
        model.pickedNumbers = $0
      }, problem: model.pickProblem, count: model.gridPages.count, isLarge: isLarge,
      isCovered: model.sheet?.isLook == true,
      isDone: model.picking.map { $0.said != nil && $0.pages.isEmpty } ?? false,
      onAll: {
        model.pickAll()
        isFocused = true
      },
      onNone: {
        model.pickPages([])
        isFocused = true
      }, onLeaveField: { isFocused = true }, onDone: { model.leaveGrid() })
  }

  private var foot: some View {
    PickFoot(
      count: model.picking?.pages.count ?? 0, leftOut: model.leftOutButPicked,
      name: Binding {
        model.picking?.name ?? model.usualNameOfPicked
      } set: {
        if $0 != model.picking?.name ?? model.usualNameOfPicked { model.picking?.name = $0 }
      }, usualName: model.usualNameOfPicked, said: model.picking?.said, isLarge: isLarge,
      isCovered: model.sheet?.isLook == true,
      onSave: { model.sendPicked(.save) }, onSend: { model.sendPicked(.send) }, onLeaveField: { isFocused = true })
  }

  private func pick(for page: Page) -> GridPage.Pick? {
    guard let picking = model.picking else { return nil }
    return GridPage.Pick(
      isPicked: picking.pages.contains(page.id), isAny: !picking.pages.isEmpty,
      isLeftOut: model.packet.index(of: page.id) == nil)
  }

  // MARK: The pages

  private var pages: some View {
    let pages = model.gridPages
    let layout = places.layout(of: pages, width: width, widths: widths)
    return ScrollView(.vertical) {
      GridRows(layout: layout, pages: pages, carry: carry) { index, page in
        GridPage(
          page: page, number: index + 1, isCurrent: page.id == model.currentPage, pick: pick(for: page),
          isChosen: model.selectedPages.contains(page.id),
          hasFocus: isFocused && model.gridHand.isSeen && page.id == model.gridHand.page,
          pictures: pictures,
          onPress: { press(page.id, $0) }, onMove: { move(page.id, by: $0) }
        )
        // What is in hand stays where it was until it is let go of, so that the others lie still under it.
        .opacity(carry.pages.contains(page.id) ? carry.isLanding ? 0 : 0.35 : 1)
        // It comes from the hand then, and not from where it was.
        .transaction { if carry.isLanding, carry.pages.contains(page.id) { $0.animation = nil } }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Space.content)) }) {
          carry.cells[page.id] = $0
          lookSoon()
          if page.id == carry.held {
            carry.land(on: GridPage.paper(of: page, in: $0), by: theme.movement(.note))
          }
        }
        .onDisappear { carry.cells[page.id] = nil }
        // Everything in it would change the document.
        .contextMenu { if model.picking == nil { StripMenu(model: model) { chosen(with: page.id) } } }
      }
      .onGeometryChange(for: Range<Int>.self) { [layout, height = viewport.height] in
        let top = -$0.frame(in: .named(Space.viewport)).minY
        return layout.pages(from: top, to: top + height)
      } action: {
        // Until the list is at the page in view, others would only be made to be thrown away.
        if carry.isPlaced { carry.near = $0 }
      }
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
      .padding(EdgeInsets(top: Self.top, leading: 40, bottom: 28, trailing: 40))
      .frame(minHeight: viewport.height, alignment: .top)
      .overlay(alignment: .topLeading) { GridCarryView(carry: carry, model: model, pictures: pictures) }
      .overlay(alignment: .topLeading) { GridSweepView(sweep: sweep) }
      .background { EdgeScrollerView(scroller: scroller) }
      .coordinateSpace(.named(Space.content))
      .onGeometryChange(for: Int.self, of: { Int($0.frame(in: .named(Space.viewport)).minY / 40) }) { _ in
        lookSoon()
      }
      .contentShape(Rectangle())
      .onDrop(of: DroppedFiles.kinds, delegate: dropping)
      // Beside the pages it lets go of the chosen ones, as in the strip. Those that are picked are lost only with *None*.
      .onTapGesture {
        isFocused = true
        model.select(pages: [])
      }
      .gesture(carrying)
    }
    // Also if the page in hand is moved to another place.
    .onChange(of: model.gridHand.page.flatMap { model.gridIndex(of: $0) }) {
      // Whoever picks with the pointer sees the page already, and the next one must not move away under it.
      if let index = $1, model.picking == nil || model.gridHand.isSeen { reveal(index, inTheMiddle: false) }
    }
    .onAppear { beginAtPage() }
    // When it is opened first, nothing has a place before this.
    .onChange(of: width) { before, _ in if before == 0 { beginAtPage() } else { showWhatGoes() } }
    .onChange(of: model.sheet?.isLook == true) { if $1 { showWhatGoes() } else { goBackFromLook() } }
    .coordinateSpace(.named(Space.viewport))
    .onGeometryChange(for: CGSize.self, of: { $0.size }) {
      viewport = $0
      lookSoon()
    }
    .onDisappear {
      letGo()
      (carry.isPlaced, carry.near, offsetBeforeLook) = (false, 0..<0, nil)
      pictures.leave(.grid)
    }
    .focusable()
    .focused($isFocused)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat], action: press)
    .onDeleteCommand { if model.picking == nil { model.holdBack(model.chosenPages) } }
    // Whatever was typed is read by now.
    .onChange(of: isFocused) { if $1 { model.endTypingNumbers() } }
  }

  private func beginAtPage() {
    // The list has to have its height first.
    DispatchQueue.main.async {
      guard model.gridIsOpen, width > 0 else { return }
      if let page = model.currentPage, let index = model.gridIndex(of: page) { reveal(index, inTheMiddle: true) }
      carry.isPlaced = true
      let top = scroller.offset - Self.top
      carry.near = places.layout(of: model.gridPages, width: width, widths: widths)
        .pages(from: top, to: top + viewport.height)
    }
  }

  /// Beside the last look there is room for fewer pages in a row, so all of them lie elsewhere. The first one that goes out
  /// is in view all the same.
  private func showWhatGoes() {
    guard model.sheet?.isLook == true, model.sendingOnly != nil else { return }
    if offsetBeforeLook == nil { offsetBeforeLook = scroller.offset }
    // The list has to have its new height first.
    DispatchQueue.main.async {
      guard model.gridIsOpen, model.sheet?.isLook == true, let first = model.outgoingPages.first,
        let index = model.gridIndex(of: first.id)
      else { return }
      reveal(index, inTheMiddle: false)
    }
  }

  private func goBackFromLook() {
    guard let before = offsetBeforeLook else { return }
    offsetBeforeLook = nil
    DispatchQueue.main.async { if model.gridIsOpen { scroller.goBack(to: before) } }
  }

  private func reveal(_ index: Int, inTheMiddle: Bool) {
    guard let frame = places.layout(of: model.gridPages, width: width, widths: widths).frame(index) else { return }
    let page = frame.offsetBy(dx: 0, dy: Self.top).insetBy(dx: 0, dy: -12)
    let around = inTheMiddle ? max((viewport.height - page.height) / 2, 0) : 0
    scroller.reveal(from: page.minY - around, to: page.maxY + around, glides: false)
  }

  /// Every page that comes into view says so, and once for all of them is enough.
  private func lookSoon() {
    guard !carry.looksSoon else { return }
    carry.looksSoon = true
    DispatchQueue.main.async {
      carry.looksSoon = false
      if model.gridIsOpen { look() }
    }
  }

  /// Says which pages can be seen, so that their pictures are drawn.
  private func look() {
    let view = CGRect(origin: CGPoint(x: 0, y: scroller.offset), size: viewport)
    let seen = carry.cells.filter { $0.value.maxY > view.minY && $0.value.minY < view.maxY }.keys
    // Only pages that are left out and lie among the others here have another place than in the document.
    let isOther = model.picking != nil && model.packet.heldPageCount > 0
    let order = isOther ? model.gridPages.map(\.id) : nil
    let ids = Set(seen)
    let places =
      order.map { order in order.indices.filter { ids.contains(order[$0]) } } ?? ids.compactMap(model.gridIndex)
    guard let first = places.min(), let last = places.max() else { return }
    pictures.see(first..<last + 1, of: order, in: .grid, width: isLarge ? 600 : 400)
  }

  private enum Space: Hashable {
    case viewport, content
  }

  // MARK: Clicks and keys

  private func pressed(_ id: Page.ID) {
    let flags = NSEvent.modifierFlags
    press(id, flags.contains(.command) ? .toggle : flags.contains(.shift) ? .extend : .plain)
  }

  private func press(_ id: Page.ID, _ click: PageSelection.Click) {
    isFocused = true
    if model.picking != nil {
      model.gridHand.isSeen = false
      if !doublePress.isSecond(on: id) { model.chooseInGrid(id, click) }
    } else if click == .plain {
      model.goFromGrid(to: id)
    } else {
      model.chooseInGrid(id, click)
    }
  }

  private func press(_ key: KeyPress) -> KeyPress.Result {
    guard model.gridIsOpen else { return .ignored }
    if key.key == .escape, sweep.start != nil {
      model.pickPages(sweep.before)
      carry.isLetGo = true
      letGo()
      return .handled
    }
    if key.key == .escape, carry.held != nil {
      carry.isLetGo = true
      letGo()
      return .handled
    }
    if key.modifiers.isDisjoint(with: [.command, .control, .option, .shift]), [.return, .space].contains(key.key) {
      // Held down it would choose the page and let go of it again.
      guard key.phase == .down else { return .handled }
      if key.key == .space {
        model.toggleInGrid()
      } else if model.picking != nil {
        // As everywhere it is the key of the main button.
        model.sendPicked(.save)
      } else {
        model.goFromGrid(to: model.gridHand.page)
      }
      return .handled
    }
    guard let known = PageKey(key, count: model.gridPages.count, columns: columns) else { return .ignored }
    // Under one of our sheets the document stays as it is.
    if case .move = known, model.sheet != nil { return .ignored }
    model.pressInGrid(known, columns: columns)
    return .handled
  }

  // MARK: Moving pages

  private func move(_ id: Page.ID, by step: Int) {
    guard model.sheet == nil, model.picking == nil, let index = model.packet.index(of: id) else { return }
    model.movePages([id], to: min(max(index + step, 0), model.packet.pages.count - 1))
  }

  /// A page that is among the chosen ones stands for all of them.
  private func chosen(with id: Page.ID) -> [Page.ID] {
    let chosen = model.selectedPages.contains(id) ? model.selectedPages : [id]
    return model.packet.pages.map(\.id).filter(chosen.contains)
  }

  /// As in the strip. The Mac's own dragging wouldn't say where they go, and has no place after the last one.
  private var carrying: some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Space.viewport))
      .onChanged { value in
        guard !carry.isLetGo, model.sheet == nil else { return }
        if model.picking != nil { return sweepOver(value) }
        if carry.held == nil || carry.isLanding {
          guard isMeant(value) else { return }
          guard let id = page(at: value.startLocation) else {
            carry.isLetGo = true
            return
          }
          // Escape is for the pages in hand now.
          isFocused = true
          carry.take(
            Set(chosen(with: id)), holding: id, pictures.images(of: id), at: model.pagesSize.thumb)
        }
        follow(value.location)
        scroller.follow(value.location.y, height: viewport.height) { follow(value.location) }
      }
      .onEnded { value in
        let (gap, held, isLetGo) = (carry.gap, carry.isLanding ? nil : carry.held, carry.isLetGo)
        scroller.stop()
        carry.isLetGo = false
        if sweep.start != nil { return sweep.end() }
        let goes = !isLetGo && held != nil && gap != nil && model.sheet == nil
        if goes { carry.letGo() } else if !carry.isLanding { carry.end() }
        guard !isLetGo else { return }
        guard let id = held else {
          // The hand shook a little during a click.
          if let id = page(at: value.startLocation) { pressed(id) }
          return
        }
        if goes, let gap {
          let moving = chosen(with: id)
          let index = model.packet.pages[..<gap.index].count { !moving.contains($0.id) }
          // The keys go on from what was moved, and not from where the last click was.
          model.gridHand.page = id
          withAnimation(theme.movement(.note)) { model.movePages(moving, to: index) }
          Task {
            // Should it ever not be told where it belongs, it is there all the same.
            try? await Task.sleep(for: .seconds(1))
            if carry.isLanding, carry.held == id { carry.end() }
          }
        }
      }
  }

  /// A drag picks every page that it goes over, wherever it began, and lets go of those that it leaves again.
  private func sweepOver(_ value: DragGesture.Value) {
    func content(_ place: CGPoint) -> CGPoint { CGPoint(x: place.x, y: place.y + scroller.offset) }
    if sweep.start == nil {
      guard isMeant(value) else { return }
      isFocused = true
      sweep.begin(at: content(value.startLocation), model.picking?.pages ?? [])
    }
    func follow() {
      let papers = carry.cells.compactMap { id, cell in
        model.gridPage(id).map { (id, GridPage.paper(of: $0, in: cell)) }
      }
      model.pickPages(sweep.go(to: content(value.location), over: papers))
    }
    follow()
    scroller.follow(value.location.y, height: viewport.height) { follow() }
  }

  private func isMeant(_ drag: DragGesture.Value) -> Bool {
    hypot(drag.translation.width, drag.translation.height) >= 10
  }

  private func page(at place: CGPoint) -> Page.ID? {
    let place = CGPoint(x: place.x, y: place.y + scroller.offset)
    return carry.cells.first { $0.value.contains(place) }?.key
  }

  private func follow(_ place: CGPoint) {
    carry.move(
      to: CGPoint(x: place.x, y: place.y + scroller.offset),
      isOver: CGRect(origin: .zero, size: viewport).contains(place), among: model.packet.pages.map(\.id))
  }

  private func letGo() {
    scroller.stop()
    carry.end()
    sweep.end()
  }

  private var dropping: GridDrop {
    GridDrop(hold: hold) { place in
      guard let place else { return letGo() }
      let seen = CGPoint(x: place.x, y: place.y - scroller.offset)
      follow(seen)
      scroller.follow(seen.y, height: viewport.height) { follow(seen) }
    } drop: { providers in
      let index = carry.gap?.index ?? model.packet.pages.count
      letGo()
      return DroppedFiles.read(providers) { model.insert(dropped: $0, at: index) }
    } mayDrop: {
      model.sheet == nil && model.picking == nil
    }
  }
}

/// Asks by itself how many pages there are and are chosen, so that all of them aren't worked out again for it.
private struct AllPagesHead: View {
  let model: DocumentModel
  let isLarge: Bool

  var body: some View {
    GlanceHead(
      count: model.packet.pageCount, leftOut: model.packet.heldPageCount, isLarge: isLarge,
      onDone: { model.leaveGrid() })
  }
}

private struct AllPagesFoot: View {
  let model: DocumentModel
  let isLarge: Bool
  /// The keys go back to the pages.
  let onPress: () -> Void

  var body: some View {
    let count = model.selectedPages.count
    GlanceFoot(
      count: count, canGo: count < model.packet.pages.count, isLarge: isLarge,
      onTurn: { act { model.turnPages($0) } }, onLeaveOut: { act { model.holdBack($0) } },
      onDelete: { act { model.delete(pages: $0) } }, onSave: { act { model.send(aim: .save, only: $0) } })
  }

  private func act(_ work: ([Page.ID]) -> Void) {
    if model.sheet == nil, !model.selectedPages.isEmpty { work(model.chosenPages) }
    onPress()
  }
}

/// The pages near what is seen, each at its place. Whoever scrolls works out only this again.
private struct GridRows<Cell: View>: View {
  let layout: GridLayout
  let pages: [Page]
  let carry: GridCarry
  @ViewBuilder let cell: (Int, Page) -> Cell

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(carry.near.clamped(to: 0..<pages.count).map { (index: $0, page: pages[$0]) }, id: \.page.id) { place in
        if let frame = layout.frame(place.index) {
          cell(place.index, place.page)
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .offset(x: frame.minX, y: frame.minY)
            .transition(.identity)
        }
      }
    }
    .frame(maxWidth: .infinity, minHeight: layout.height, maxHeight: layout.height, alignment: .topLeading)
  }
}

/// Asks for its picture by itself, so that a page that was scrolled out of sight lets go of it as well.
private struct GridPaper: View {
  let id: Page.ID
  let pictures: PagePictures

  var body: some View { ThumbPaper(images: pictures.images(of: id)) }
}

struct GridPage: View {
  let page: Page
  let number: Int
  let isCurrent: Bool
  /// Nil while nothing is picked here.
  let pick: Pick?
  let isChosen: Bool
  let hasFocus: Bool
  let pictures: PagePictures
  /// With Command or Shift it is chosen, and the grid stays.
  let onPress: (PageSelection.Click) -> Void
  let onMove: (_ step: Int) -> Void

  struct Pick: Equatable {
    let isPicked: Bool
    /// Whether any page is.
    let isAny: Bool
    let isLeftOut: Bool
  }

  @State private var isHovered = false

  var body: some View {
    let words = Words.current.pages
    // Which page is in view has nothing to do with which ones are picked.
    let isStrong = pick?.isPicked ?? isCurrent
    VStack(spacing: GridLayout.overNumber) {
      if let pick {
        paper.pickable(isPicked: pick.isPicked, isAny: pick.isAny, isHovered: isHovered, isLeftOut: pick.isLeftOut)
      } else {
        paper.pageRing(isCurrent: isCurrent, isHovered: isHovered)
      }
      Text(pick?.isLeftOut == true ? Words.current.picking.leftOut(number) : "\(number)")
        .font(.system(size: 12, weight: isStrong ? .semibold : .regular).monospacedDigit())
        .foregroundStyle((isStrong ? Palette.text : Palette.sage).color)
        .lineLimit(1)
        .frame(height: GridLayout.number)
    }
    .pageCell(isChosen: isChosen, hasFocus: hasFocus)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .onTapGesture {
      let flags = NSEvent.modifierFlags
      onPress(flags.contains(.command) ? .toggle : flags.contains(.shift) ? .extend : .plain)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(words.page(number))
    .accessibilityValue(value)
    .accessibilityAddTraits(isChosen || pick?.isPicked == true ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { onPress(.plain) }
    .accessibilityActions {
      if pick == nil {
        Button(words.choose) { onPress(.toggle) }
        Button(words.moveUp) { onMove(-1) }
        Button(words.moveDown) { onMove(1) }
      }
    }
  }

  private var paper: some View {
    GridPaper(id: page.id, pictures: pictures)
      .aspectRatio(1 / Self.shape(of: page), contentMode: .fit)
      .casting(CastShadow.thumb)
  }

  private var value: String {
    let words = Words.current
    let all =
      pick.map { [$0.isPicked ? words.picking.picked : nil, $0.isLeftOut ? words.margin.leftOut : nil] }
      ?? [isChosen ? words.pages.chosen : nil, isCurrent ? words.pages.current : nil]
    return all.compactMap { $0 }.joined(separator: ", ")
  }

  /// Without its number.
  static func paper(of page: Page, in cell: CGRect) -> CGRect {
    CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: cell.width * shape(of: page))
  }

  /// Height divided by width, as it is shown.
  static func shape(of page: Page) -> CGFloat { PageShape.shown(page.size.height / max(page.size.width, 1)) }
}
