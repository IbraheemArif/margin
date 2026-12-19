import AppKit
import MarginCore
import MarginUI

/// Shows a document on the desk: where its pages lie, which of them are drawn, and what is in hand.
///
/// It holds no part of the document. Everything it shows comes from the model, and everything a
/// person does goes there first.
@MainActor
public final class DeskController: NSObject, DeskShowing {
  public let model: DocumentModel
  public let view = DeskView()
  public let scrollView: DeskScrollView
  public let place = DeskPlace()
  public let margin = MarginState()
  public let pictures = PagePictures()
  public let flights = Flights()
  /// The margin or the tray have to go somewhere else.
  var onPlaceChange: () -> Void = {}

  private(set) var layout: DeskLayout
  var rule = ZoomRule.opening
  let painter = PagePainter()
  private(set) var pageLayers: [Page.ID: PageLayer] = [:]
  var shadows: [Page.ID: CALayer] = [:]
  /// The pages as they were shown last, to see what changed.
  private var shown: [Page] = []
  /// And those before them.
  private(set) var shownBefore: Set<Page.ID> = []
  private var faces: [PageFace] = []

  let glider = ScrollGlider()
  var pinch: Pinch?
  /// The same for Command and scrolling.
  var wheel: Pinch?
  private var settling: DispatchWorkItem?
  /// A page someone chose stays the current one until they scroll.
  private var chosenPage: Page.ID?
  private var pageSaidAt: TimeInterval = 0
  private var lastTop: CGFloat = 0
  private var isGoingDown = true

  var gesture: (any PointerGesture)?
  /// The press that `gesture` belongs to.
  var held: Held?
  let edge = EdgePull()
  /// When the desk was last scrolled by something that is held near its edge.
  var lastEdgeStep: TimeInterval = 0
  var nudging: Nudging?
  /// Where the pointer was seen last, while it is over the desk and nothing that lies on it.
  var pointed: NSEvent?
  /// What the pointer looks like, as far as the desk decides.
  package var pointer = NSCursor.arrow
  /// What lies over the paper at the foot of the window, such as the tray, in the window's points.
  var covers: () -> [CGRect] = { [] }
  lazy var overlay = DeskOverlay(in: view.overlay)
  lazy var typing = TypingController(self)
  lazy var accessibility = DeskAccessibility(self)

  public init(_ model: DocumentModel) {
    self.model = model
    scrollView = DeskScrollView(view)
    layout = DeskLayout(pages: [], zoom: 1, viewport: CGSize(width: 800, height: 600))
    super.init()
    view.controller = self
    scrollView.controller = self
    model.desk = self
    model.cover = { [pictures] in pictures.cover }
    model.finishCover = { [pictures, weak model] in
      await pictures.updateCover(model?.packet.pages.first)
    }
    pictures.onCover = { [weak model] in model?.coverChanged() }
    pictures.onSheet = { [weak self] id in self?.roughIsReady(id) }
    flights.landed = { [weak self] id in self?.landed(id) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
      object: scrollView.contentView)
  }

  /// Puts the document on the desk for the first time.
  public func begin() {
    documentChanged(moves: false)
    model.readNewPages()
    model.readTitles()
    followDetails()
  }

  /// What is written down in the settings is offered at once.
  private func followDetails() {
    withObservationTracking {
      _ = model.person.details
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.followDetails()
          self?.updateMargin()
        }
      }
    }
  }

  public func end() {
    NotificationCenter.default.removeObserver(self)
    breakOffGesture()
    glider.stop()
    settling?.cancel()
    pictures.stop()
    for layer in pageLayers.values { layer.discard() }
    pageLayers = [:]
    typing.end()
  }

  // MARK: Measures

  var paperTop: CGFloat { layout.paperTop }

  var pixels: CGFloat { view.window?.backingScaleFactor ?? 2 }
  var viewport: CGSize { scrollView.contentView.bounds.size }
  var origin: CGPoint { scrollView.contentView.bounds.origin }
  /// What can be seen, on the desk. The margin covers the rest of the paper when it is wide.
  var visible: CGRect {
    CGRect(origin: origin, size: viewport)
  }

  func sheet(of page: Page.ID) -> DeskLayout.Sheet? {
    layout.index(of: page).map { layout.sheets[$0] }
  }

  private func makeLayout(zoom: CGFloat? = nil) -> DeskLayout {
    let pages = model.packet.pages
    var wanted = zoom ?? layout.zoom
    if zoom == nil, rule.follows {
      let page = model.currentPage.flatMap { model.page($0) } ?? pages.first
      wanted = rule.zoom(
        widest: pages.map(\.size.width).max() ?? 612, page: page?.size ?? .zero, viewport: viewport)
    }
    return DeskLayout(
      pages: pages.map { ($0.id, $0.size) }, zoom: wanted, viewport: viewport, pixels: pixels)
  }

  // MARK: What the model says

  public func documentChanged(moves: Bool) {
    let pages = model.packet.pages
    if faces == model.faces, !shown.isEmpty { return marksChanged(pages, moves: moves) }
    faces = model.faces
    let next = makeLayout()
    let leaving = moves ? leavingPages(pages) : []
    let notes = margin.notes
    if next != layout { lay(out: next, keeping: anchorForChange(), moves: moves) }
    for page in pages {
      guard let layer = pageLayers[page.id], let old = shown.first(where: { $0.id == page.id })
      else { continue }
      if old.look != page.look { turn(layer, from: old, to: page, moves: moves) }
      if old.marks != page.marks { showMarks(of: page, moves: moves) }
    }
    shownBefore = Set(shown.map(\.id))
    shown = pages
    pictures.update(
      pages + heldPages, near: model.currentPage.flatMap { layout.index(of: $0) } ?? 0)
    Task { [pictures] in await pictures.updateCover(pages.first) }
    if moves { letComeBack(pages, from: notes) }
    showVisible()
    handChanged()
    letLeave(leaving)
  }

  /// The pages are the same, and only something on them is different. While someone drags a mark
  /// this happens with every report of the pointer.
  private func marksChanged(_ pages: [Page], moves: Bool) {
    for (old, page) in zip(shown, pages) where old.marks != page.marks {
      showMarks(of: page, moves: moves)
      pictures.markSoon(page)
    }
    shown = pages
    handChanged()
  }

  private func turn(_ layer: PageLayer, from old: Page, to page: Page, moves: Bool) {
    layer.show(page, rough: pictures.sheet(of: page) ?? pictures.turnedSheet(of: page, from: old))
    let turns = (page.turn.count - old.turn.count + 4) % 4
    if moves, turns > 0 {
      // The short way round, from how it lay before.
      let quarter = CGFloat(turns == 3 ? 1 : -turns) * .pi / 2
      Glide.turn(layer.paper, from: quarter, seconds: Motion.page.seconds)
    }
    showMarks(of: page, moves: false)
  }

  private func showMarks(of page: Page, moves: Bool) {
    guard let layer = pageLayers[page.id], let sheet = sheet(of: page.id) else { return }
    layer.showMarks(
      of: page, pixels: pixels * sheet.scale.width, visible: seen(of: sheet), moves: moves)
  }

  public func handChanged() {
    // First the notes. A blank isn't pointed at any more when its note has gone.
    updateMargin()
    for id in pageLayers.keys { showBlanks(on: id) }
    typing.update()
    overlay.update(self)
    prepareWords()
    accessibility.changed()
    showPointer()
  }

  public func typedTextChanged() { typing.takeFromModel() }

  func showBlanks(on id: Page.ID) {
    guard let layer = pageLayers[id] else { return }
    let tool = model.tool
    layer.show(
      model.blanks(on: id).compactMap { blank in
        let place = BlankPlace(page: id, blank: blank.id)
        if model.activeBlank == place { return .init(blank: blank, state: .active) }
        let isPointed = model.pointedNote == .blank(place)
        guard isPointed || (model.isEmpty(blank, at: place) && !blank.isOptional),
          isPointed || (blank.kind == .signature ? tool == .sign : tool == .fill)
        else { return nil }
        if let choice = blank.choice, !isPointed, model.isAnswered(choice, on: id) { return nil }
        return .init(blank: blank, state: isPointed ? .pointed : .waiting)
      })
  }

  // MARK: Laying out

  /// What to keep in its place while everything round it changes.
  struct Anchor {
    var page: Page.ID
    var point: CGPoint
    /// Where that is now, from the top left of what is seen.
    var seen: CGPoint
  }

  func anchor(at seen: CGPoint) -> Anchor? {
    let point = CGPoint(x: origin.x + seen.x, y: origin.y + seen.y)
    guard let index = layout.nearestPage(to: point.y) else { return nil }
    let sheet = layout.sheets[index]
    return Anchor(page: sheet.id, point: sheet.onPage(point), seen: seen)
  }

  /// The place a person reads is in the upper third. At the very top the top is kept.
  private func anchorForChange() -> Anchor? {
    guard origin.y > 2 else { return nil }
    let before = layout.viewport
    let seen = CGPoint(x: viewport.width / 2, y: viewport.height / 3)
    guard var anchor = anchor(at: CGPoint(x: before.width / 2, y: before.height / 3)) else {
      return nil
    }
    anchor.seen = seen
    if model.page(anchor.page) != nil { return anchor }
    // The page that was there is gone. The one after it, or else before it, takes its place.
    guard let index = layout.index(of: anchor.page) else { return nil }
    let left =
      layout.sheets[index...].first { model.page($0.id) != nil }
      ?? layout.sheets[..<index].last { model.page($0.id) != nil }
    return left.map { Anchor(page: $0.id, point: CGPoint(x: 0, y: $0.size.height), seen: seen) }
  }

  func lay(out next: DeskLayout, keeping anchor: Anchor?, moves: Bool) {
    let old = layout
    layout = next
    Glide.still {
      view.setFrameSize(next.size)
      if let anchor, let index = next.index(of: anchor.page) {
        let point = next.sheets[index].onDesk(anchor.point)
        scroll(to: CGPoint(x: point.x - anchor.seen.x, y: point.y - anchor.seen.y))
      } else if old.sheets.isEmpty {
        scroll(to: startingPoint)
      } else {
        scroll(to: origin)
      }
    }
    for (id, layer) in pageLayers {
      guard let sheet = sheet(of: id) else { continue }
      let seconds = moves ? Motion.page.seconds : nil
      layer.place(sheet, moving: seconds)
      if let shadow = shadows[id] {
        let frame = PageShadow.frame(around: sheet.frame)
        if let seconds {
          Glide.resize(shadow, to: CGRect(origin: .zero, size: frame.size), seconds: seconds)
          Glide.move(shadow, to: CGPoint(x: frame.midX, y: frame.midY), seconds: seconds)
        } else {
          shadow.frame = frame
        }
      }
    }
    if place.zoom != Double(next.zoom) { place.zoom = Double(next.zoom) }
    updatePlace()
    updateMargin()
  }

  /// Wide paper begins at its left edge.
  private var startingPoint: CGPoint { .zero }

  func scroll(to point: CGPoint) {
    let place = within(point)
    let point = CGPoint(
      x: (place.x * pixels).rounded() / pixels, y: (place.y * pixels).rounded() / pixels)
    scrollView.contentView.setBoundsOrigin(point)
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  /// The window got another size.
  func viewportChanged() {
    guard viewport.width > 1, viewport.height > 1 else { return }
    let next = makeLayout()
    guard next != layout else { return }
    let anchor = layout.sheets.isEmpty ? nil : anchorForChange()
    lay(out: next, keeping: anchor, moves: false)
    showVisible(isResting: false)
    settleSoon()
    overlay.update(self)
    typing.place()
  }

  func pixelsChanged() {
    layout = makeLayout(zoom: layout.zoom)
    lay(out: layout, keeping: nil, moves: false)
    showVisible()
  }

  // MARK: Scrolling

  @objc private func scrolled() {
    let top = origin.y
    if top != lastTop { isGoingDown = top > lastTop }
    let distance = abs(top - lastTop)
    lastTop = top
    updatePlace()
    // Past a window at a time nobody reads, and what comes to rest is drawn then.
    showVisible(isResting: distance < viewport.height * 0.8)
    if distance >= viewport.height * 0.8 { settleSoon() }
    follow()
  }

  private func updatePlace() {
    let scroll = origin.y - layout.paperTop
    if place.scroll != scroll { place.scroll = scroll }
    if place.left != origin.x { place.left = origin.x }
    let left = layout.marginLeft(scrolled: origin.x)
    let middle = layout.paperMiddle(scrolled: origin.x)
    if place.marginLeft != left || place.paperMiddle != middle {
      place.marginLeft = left
      place.paperMiddle = middle
      onPlaceChange()
    }
    updateCurrentPage()
  }

  /// Says which page is in the middle. While pages fly by it is said only now and then, because
  /// the strip at the left follows it, and nobody can read along.
  private func updateCurrentPage() {
    let index = layout.nearestPage(to: origin.y + viewport.height * 0.4)
    let current = chosenPage ?? index.map { layout.sheets[$0].id }
    guard model.currentPage != current else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard chosenPage != nil || now - pageSaidAt > 0.15 else { return settleSoon() }
    pageSaidAt = now
    model.currentPage = current
    updateHead()
  }

  /// The person scrolls, so nothing else may.
  func userScrolls() {
    breakOff()
    chosenPage = nil
    model.findStart = nil
  }

  /// Ends what moves by itself. Pages on their way to another size get there at once, because
  /// nobody asked for a size in between.
  func breakOff() {
    if glider.purpose == .size { glider.finish() } else { glider.stop() }
  }

  /// How far one step of a wheel goes. macOS counts in lines, and says more of them for a wheel
  /// that is turned quickly, but less than one for a slow step.
  private static let wheelStep: CGFloat = 48

  /// A step of a mouse wheel.
  func turnWheel(_ event: NSEvent) {
    func way(_ lines: CGFloat, _ room: CGFloat) -> CGFloat {
      guard lines != 0 else { return 0 }
      let distance = min(max(abs(lines), 1) * Self.wheelStep, room * 0.8)
      return lines > 0 ? -distance : distance
    }
    glide(
      by: CGSize(
        width: way(event.scrollingDeltaX, viewport.width),
        height: way(event.scrollingDeltaY, viewport.height)))
  }

  /// A step with the wheel or a key. The paper glides there, and a next step goes on from where this
  /// one ends.
  func glide(by way: CGSize) {
    let goesOn = glider.isMoving && glider.purpose == .step
    if !goesOn { userScrolls() }
    let start = goesOn ? glider.goal : origin
    let end = within(CGPoint(x: start.x + way.width, y: start.y + way.height))
    guard end != origin else { return glider.stop() }
    guard !Glide.reducesMotion else { return scroll(to: end) }
    glider.go(
      .step, from: origin, to: end, seconds: Motion.slip.seconds, on: view.window?.screen
    ) { [weak self] point in self?.scroll(to: point) }
  }

  /// The nearest place that can be scrolled to.
  func within(_ point: CGPoint) -> CGPoint {
    CGPoint(
      x: min(max(point.x, 0), max(layout.size.width - viewport.width, 0)),
      y: min(max(point.y, 0), max(layout.size.height - viewport.height, 0)))
  }

  /// Draws sharp pictures once nothing has moved for a moment.
  func settleSoon() {
    settling?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.pageSaidAt = 0
        self?.updateCurrentPage()
        self?.showVisible()
        self?.showPointer()
      }
    }
    settling = work
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(90), execute: work)
  }

  // MARK: Drawing what can be seen

  /// - Parameter isResting: False while things move too quickly for sharp pictures to be worth it.
  func showVisible(isResting: Bool = true) {
    let visible = visible
    // One more window in each direction has its paper ready, and where it is going a little more.
    let reach = visible.height
    let near = layout.pages(
      from: visible.minY - reach * (isGoingDown ? 0.6 : 1.2),
      to: visible.maxY + reach * (isGoingDown ? 1.2 : 0.6))
    let nearIDs = Set(near.map { layout.sheets[$0].id })
    Glide.still {
      for (id, layer) in pageLayers where !nearIDs.contains(id) {
        layer.discard()
        pageLayers[id] = nil
        shadows.removeValue(forKey: id)?.removeFromSuperlayer()
      }
      for index in near {
        let sheet = layout.sheets[index]
        let page = model.packet.pages[index]
        let layer = pageLayers[sheet.id] ?? add(page, sheet)
        guard isResting else { continue }
        model.texts.read(page)
        let seen = seen(of: sheet)
        layer.sharpen(
          for: sheet, pixels: pixels, visible: seen,
          ahead: part(of: sheet, in: visible.insetBy(dx: -reach * 0.3, dy: -reach * 0.7)),
          isUrgent: sheet.frame.intersects(visible))
        layer.showMarks(
          of: page, pixels: pixels * sheet.scale.width, visible: seen, moves: false)
      }
    }
  }

  private func add(_ page: Page, _ sheet: DeskLayout.Sheet) -> PageLayer {
    let layer = PageLayer(page, painter: painter)
    layer.show(page, rough: pictures.sheet(of: page))
    layer.place(sheet)
    view.pages.addSublayer(layer.paper)
    pageLayers[page.id] = layer
    if model.wordSelection != nil || model.find.isOpen { overlay.update(self) }
    let shadow = PageShadow.layer()
    shadow.frame = PageShadow.frame(around: sheet.frame)
    view.shadows.addSublayer(shadow)
    shadows[page.id] = shadow
    if flights.isFlying(page.id) {
      // It is still in the air, and this is where it will land.
      layer.paper.opacity = 0
      shadow.opacity = 0
    }
    showBlanks(on: page.id)
    return layer
  }

  private func roughIsReady(_ id: Page.ID) {
    guard let layer = pageLayers[id], let page = model.page(id) else {
      if model.page(id) == nil { updateMargin() }
      return
    }
    Glide.still { layer.show(page, rough: pictures.sheet(of: page)) }
  }

  /// What can be seen of a page, in its own points from its top left.
  func seen(of sheet: DeskLayout.Sheet) -> CGRect { part(of: sheet, in: visible) }

  private func part(of sheet: DeskLayout.Sheet, in area: CGRect) -> CGRect {
    let part = sheet.frame.intersection(area)
    guard !part.isNull else { return .zero }
    return CGRect(
      x: (part.minX - sheet.frame.minX) / sheet.scale.width,
      y: (part.minY - sheet.frame.minY) / sheet.scale.height,
      width: part.width / sheet.scale.width, height: part.height / sheet.scale.height)
  }

  /// Whether everything that can be seen is as sharp as it gets.
  public var isSharp: Bool {
    layout.pages(from: visible.minY, to: visible.maxY).allSatisfy {
      pageLayers[layout.sheets[$0].id]?.isSharp == true
    }
  }

  // MARK: Going somewhere

  public func reveal(_ page: Page.ID, _ area: CGRect?, isGentle: Bool) {
    guard let sheet = sheet(of: page) else { return }
    chosenPage = page
    defer {
      updatePlace()
      updateHead()
    }
    guard let area else {
      // A whole page goes to the top, with a little of the desk over it.
      let top = sheet.frame.minY - min(layout.paperTop, 24)
      return go(to: CGPoint(x: origin.x, y: top), isGentle: isGentle)
    }
    let target = sheet.onDesk(area)
    if !isSeen(target) {
      let point = place(toSee: target, isGentle: isGentle)
      if point != origin { go(to: point, isGentle: isGentle) }
    }
  }

  /// Brings the caret into view, and no further than it has to. Typing isn't going somewhere, unless
  /// the person has scrolled away.
  func keepInView(_ caret: CGRect) {
    let target = caret.insetBy(dx: -2, dy: -2)
    guard !isSeen(target) else { return }
    let isNear = visible.insetBy(dx: 0, dy: -2 * target.height).intersects(target)
    scroll(to: place(toSee: target, isGentle: !isNear))
  }

  /// To the text that is being typed, or else to the paper.
  public func takeKeyboard() {
    if !typing.takeKeyboard() { view.window?.makeFirstResponder(view) }
  }

  /// What can be seen of the paper, beside the margin and over the foot of the window.
  private var free: CGRect {
    var free = visible
    free.size.width = min(free.width, layout.marginLeft(scrolled: origin.x))
    return free
  }

  public var seesSelectedWords: Bool {
    model.selectedLetters.contains { page, letters in
      guard let sheet = sheet(of: page.id), let text = model.texts.text(on: page) else {
        return false
      }
      return text.areas(of: letters, except: page.blackAreas).contains {
        sheet.onDesk($0).intersects(free)
      }
    }
  }

  /// Whether a place can be seen well enough, so that the page stays where it is. Of something
  /// small that is all of it, and of something large a good part.
  private func isSeen(_ target: CGRect) -> Bool {
    let seen = target.intersection(free)
    guard !seen.isNull else { return false }
    if seen.height >= free.height / 2 { return true }
    func size(_ rect: CGRect) -> CGFloat {
      rect.isNull ? 0 : max(rect.width, 1) * max(rect.height, 1)
    }
    let hidden = covers().reduce(0) { sum, cover in
      sum + size(view.convert(cover, from: nil).intersection(seen))
    }
    return (size(seen) - hidden) / size(target) >= (target.height < 60 ? 0.95 : 0.5)
  }

  /// Where to scroll. Someone who goes somewhere sees it in the upper half of the window, and what
  /// is typed or moved by the arrow keys comes just into view, so that it can be followed.
  private func place(toSee target: CGRect, isGentle: Bool) -> CGPoint {
    let free = free
    var point = origin
    // The tray and its options cover the foot of the window.
    let foot = covers().reduce(80) { max($0, free.maxY - view.convert($1, from: nil).minY) } + 16
    let room = CGRect(
      x: free.minX, y: free.minY + 16, width: free.width, height: max(free.height - 16 - foot, 1))
    if target.minY < room.minY || target.maxY > room.maxY {
      if isGentle || target.height > room.height {
        point.y = target.midY - (free.height - foot) * 0.42
      } else {
        point.y += target.minY < room.minY ? target.minY - room.minY : target.maxY - room.maxY
      }
    }
    if target.minX < free.minX || target.maxX > free.maxX {
      if target.width > free.width - 48 {
        // Of something that is wider than the window the beginning matters.
        point.x = target.minX - 24
      } else if isGentle {
        point.x = target.midX - free.width / 2
      } else {
        point.x += target.minX < free.minX ? target.minX - free.minX - 24 : target.maxX - free.maxX + 24
      }
    }
    return point
  }

  private func go(to point: CGPoint, isGentle: Bool) {
    guard isGentle, !Glide.reducesMotion else {
      glider.stop()
      return scroll(to: point)
    }
    glider.go(
      .place, from: origin, to: within(point), seconds: Motion.travel.seconds,
      on: view.window?.screen
    ) { [weak self] point in self?.scroll(to: point) }
  }
}
