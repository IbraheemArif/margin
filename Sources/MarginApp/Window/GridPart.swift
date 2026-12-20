import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// All pages at a glance, over the whole window: to find one, and to put them in another order.
struct GridPart: View {
  let model: DocumentModel

  private static let narrowest: CGFloat = 168
  static let gap: CGFloat = 26
  @Themed private var theme
  @State private var width: CGFloat = 0
  @State private var viewport = CGSize.zero
  @State private var carry = GridCarry()
  @State private var scroller = EdgeScroller()
  @FocusState private var isFocused: Bool

  /// As many as `LazyVGrid` puts side by side. It doesn't say so itself.
  private var columns: Int { max(Int((width + Self.gap) / (Self.narrowest + Self.gap)), 1) }

  var body: some View {
    ZStack {
      if model.gridIsOpen {
        ScrollViewReader { proxy in
          ScrollView(.vertical) {
            LazyVGrid(
              columns: [GridItem(.adaptive(minimum: Self.narrowest, maximum: 220), spacing: Self.gap)], spacing: 28
            ) {
              ForEach(Array(model.packet.pages.enumerated()), id: \.element.id) { index, page in
                GridPage(
                  page: page, number: index + 1, isCurrent: page.id == model.currentPage,
                  isChosen: model.selectedPages.contains(page.id),
                  hasFocus: isFocused && model.gridHand.isSeen && page.id == model.gridHand.page,
                  onPress: { press(page.id, $0) }, onMove: { move(page.id, by: $0) },
                  onDraw: { carry.pictures[page.id] = $0 }
                )
                .id(page.id)
                // What is in hand stays where it was until it is let go of, so that the others lie still under it.
                .opacity(carry.pages.contains(page.id) ? carry.isLanding ? 0 : 0.35 : 1)
                // It comes from the hand then, and not from where it was.
                .transaction { if carry.isLanding, carry.pages.contains(page.id) { $0.animation = nil } }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Space.content)) }) {
                  carry.cells[page.id] = $0
                  if page.id == carry.held {
                    carry.land(on: GridPage.paper(of: page, in: $0), by: theme.movement(.note))
                  }
                }
                .onDisappear { carry.lostSight(of: page.id) }
                .contextMenu { StripMenu(model: model, pages: chosen(with: page.id)) }
              }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
            .padding(EdgeInsets(top: 28, leading: 40, bottom: 120, trailing: 40))
            .frame(minHeight: viewport.height, alignment: .top)
            .overlay(alignment: .topLeading) { GridCarryView(carry: carry, model: model) }
            .background { EdgeScrollerView(scroller: scroller) }
            .coordinateSpace(.named(Space.content))
            .contentShape(Rectangle())
            .onDrop(of: DroppedFiles.kinds, delegate: dropping)
            // Beside the pages it lets go of the chosen ones, as in the strip.
            .onTapGesture { model.select(pages: []) }
            .gesture(carrying)
          }
          // Also if the page in hand is moved to another place.
          .onChange(of: model.gridHand.page.flatMap { model.packet.index(of: $0) }) {
            if $1 != nil, let page = model.gridHand.page { proxy.scrollTo(page) }
          }
          .onAppear { if let page = model.currentPage { proxy.scrollTo(page, anchor: .center) } }
          .coordinateSpace(.named(Space.viewport))
          .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { viewport = $0 })
          .onDisappear { letGo() }
        }
        .background(Palette.desk.color)
        .answersToPointer()
        .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .focusable()
    .focused($isFocused)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat], action: press)
    .onDeleteCommand { model.holdBack(model.chosenPages) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.pages.pages)
    .animation(.easeOut(duration: 0.18), value: model.gridIsOpen)
    .environment(\.colorScheme, .dark)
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
    if click == .plain { model.goFromGrid(to: id) } else { model.chooseInGrid(id, click) }
  }

  private func press(_ key: KeyPress) -> KeyPress.Result {
    guard model.gridIsOpen else { return .ignored }
    if key.key == .escape, carry.held != nil {
      carry.isLetGo = true
      letGo()
      return .handled
    }
    if key.modifiers.isDisjoint(with: [.command, .control, .option, .shift]), [.return, .space].contains(key.key) {
      // Held down it would choose the page and let go of it again.
      guard key.phase == .down else { return .handled }
      if key.key == .space { model.toggleInGrid() } else { model.goFromGrid(to: model.gridHand.page) }
      return .handled
    }
    guard let known = PageKey(key, count: model.packet.pages.count, columns: columns) else { return .ignored }
    // Under one of our sheets the document stays as it is.
    if case .move = known, model.sheet != nil { return .ignored }
    model.pressInGrid(known, columns: columns)
    return .handled
  }

  // MARK: Moving pages

  private func move(_ id: Page.ID, by step: Int) {
    guard model.sheet == nil, let index = model.packet.index(of: id) else { return }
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
        if carry.held == nil || carry.isLanding {
          guard isMeant(value) else { return }
          guard let id = page(at: value.startLocation) else {
            carry.isLetGo = true
            return
          }
          // Escape is for the pages in hand now.
          isFocused = true
          carry.take(Set(chosen(with: id)), holding: id, at: model.pagesSize.thumb)
        }
        follow(value.location)
        scroller.follow(value.location.y, height: viewport.height) { follow(value.location) }
      }
      .onEnded { value in
        let (gap, held, isLetGo) = (carry.gap, carry.isLanding ? nil : carry.held, carry.isLetGo)
        scroller.stop()
        carry.isLetGo = false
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
  }

  private var dropping: GridDrop {
    GridDrop { place in
      guard let place else { return letGo() }
      let seen = CGPoint(x: place.x, y: place.y - scroller.offset)
      follow(seen)
      scroller.follow(seen.y, height: viewport.height) { follow(seen) }
    } drop: { providers in
      let index = carry.gap?.index ?? model.packet.pages.count
      letGo()
      return DroppedFiles.read(providers) { model.insert(dropped: $0, at: index) }
    } mayDrop: {
      model.sheet == nil
    }
  }
}

private struct GridPage: View {
  let page: Page
  let number: Int
  let isCurrent: Bool
  let isChosen: Bool
  let hasFocus: Bool
  /// With Command or Shift it is chosen, and the grid stays.
  let onPress: (PageSelection.Click) -> Void
  let onMove: (_ step: Int) -> Void
  let onDraw: (CGImage) -> Void

  @State private var picture: CGImage?
  @State private var isHovered = false

  var body: some View {
    let words = Words.current.pages
    VStack(spacing: 8) {
      ZStack {
        Color.white
        if let picture { Image(decorative: picture, scale: 2).resizable().interpolation(.high) }
      }
      .aspectRatio(1 / Self.shape(of: page), contentMode: .fit)
      .casting(CastShadow.thumb)
      .overlay {
        Rectangle().strokeBorder(Palette.sage.color, lineWidth: isCurrent ? 3 : isHovered ? 1.5 : 0)
      }
      Text("\(number)")
        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular).monospacedDigit())
        .foregroundStyle((isCurrent ? Palette.text : Palette.sage).color)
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
    .accessibilityValue(
      [isChosen ? words.chosen : nil, isCurrent ? words.current : nil].compactMap { $0 }.joined(separator: ", ")
    )
    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { onPress(.plain) }
    .accessibilityAction(named: words.choose) { onPress(.toggle) }
    .accessibilityAction(named: words.moveUp) { onMove(-1) }
    .accessibilityAction(named: words.moveDown) { onMove(1) }
    .task(id: Face(look: page.look, marks: page.marks)) {
      picture = await Self.draw(page) ?? picture
      if let picture { onDraw(picture) }
    }
  }

  private struct Face: Equatable {
    let look: Page.Look
    let marks: [Mark]
  }

  /// Without its number.
  static func paper(of page: Page, in cell: CGRect) -> CGRect {
    CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: cell.width * shape(of: page))
  }

  nonisolated private static func aspect(of page: Page) -> CGFloat { page.size.height / max(page.size.width, 1) }
  /// Height divided by width, as it is shown.
  nonisolated private static func shape(of page: Page) -> CGFloat { PageShape.shown(aspect(of: page)) }

  nonisolated private static func draw(_ page: Page) async -> CGImage? {
    await Task.detached(priority: .userInitiated) {
      let width = 400
      let height = Int((CGFloat(width) * shape(of: page)).rounded())
      let whole = PageShape.whole(aspect(of: page), filling: CGSize(width: width, height: height))
      guard height > 0, !Task.isCancelled, let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      // From its top left corner, as it is read.
      context.translateBy(x: 0, y: CGFloat(height) - whole.height)
      context.scaleBy(x: whole.width / max(page.size.width, 1), y: whole.height / max(page.size.height, 1))
      page.draw(in: context)
      return context.makeImage()
    }.value
  }
}
