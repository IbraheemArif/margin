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
  /// What lies over the desk has to go somewhere else.
  var onPlaceChange: () -> Void = {}
  /// Tab goes on to another part of the window.
  var onLeave: (_ backwards: Bool) -> Void = { _ in }
  /// Escape was pressed with nothing in hand.
  var onLastEscape: () -> Void = {}

  private(set) var layout: DeskLayout { didSet { layoutChange += 1 } }
  /// Goes up whenever the pages may lie elsewhere.
  private(set) var layoutChange = 0
  /// How large the pages are. Someone who chooses one that goes with the window means the window as it is
  /// then.
  var rule = ZoomRule.comfortable { didSet { fittedRoom = nil } }
  /// The room that the pages were fitted to last.
  private var fittedRoom: CGSize?
  /// The one that the desk was laid out in last.
  private var laidOutIn: Room?
  /// The room there was when the pages began to glide to the size they have now.
  var roomAtGlide: CGSize?
  let painter = PagePainter()
  private(set) var pageLayers: [Page.ID: PageLayer] = [:]
  var shadows: [Page.ID: CALayer] = [:]
  /// The pages as they were laid out last.
  private var faces: [PageFace] = []
  private var made: (plan: LayoutPlan, layout: DeskLayout)?
  /// The notes that the margin shows, the numbers of their pages, and how the pages lay when they were put level.
  var levelNotes: (notes: [PageNotes], numbers: [Int?], layout: Int)?

  /// The note that came under a pointer while the pages changed their size, or none of them. Nil if nothing has to be said.
  var pointedLater: NoteTarget??

  let glider = ScrollGlider()
  /// How the pages were before the last change to them, where the paper was then, and where it was afterwards.
  private var placeBefore: (faces: [PageFace], came: CGPoint, left: CGPoint)?
  var pageTurn = PageTurn()
  var usualView: UsualView?
  var lens: Lens?
  /// While one place after another is written in.
  var closeUp: CloseUp?
  var ending: Task<Void, Never>?
  /// While the paper has come close for a walk from blank to blank.
  var camera: Camera?
  /// While what is seen still comes to where the desk is laid out.
  var flight: Flight?
  let flightBeat = FrameBeat()
  /// When the picture will be seen that is being made of it. Nil in between.
  var flightSeenAt: CFTimeInterval?
  /// The same of the last one that was made. What goes along with the paper is never put further back than that.
  var flightToldAt: CFTimeInterval = 0
  /// The desk is laid out with the pages of before, although there are others by now.
  var laysAsItWas = false
  /// The hand that leads the size of the pages, what it says, and the beat of the screen that shows it.
  var leader: Leader?
  var reports = HandReports()
  let leadBeat = FrameBeat()
  /// What is seen of that while the desk isn't laid out that way yet.
  var lead: Lead?
  /// Waits for a hand that doesn't say when it lets go.
  var handEnds: DispatchWorkItem?
  /// Two fingers of a pinch are down.
  var pinch: Pinch?
  /// The last fingers that moved over the trackpad had Command with them and changed the size.
  var slides = false
  /// The paper has begun to come from elsewhere. What lies beside it comes from this far at its left, in this time.
  var onFlight: (_ margin: CGFloat, _ middle: CGFloat, _ seconds: Double) -> Void = { _, _, _ in }
  /// The margin isn't level with anything while the paper is seen from close by.
  var onCloseUp: (Bool) -> Void = { _ in }
  /// Whether the margin stands beside the paper, and takes its room.
  private(set) var hasMargin = true
  /// How wide the last look is while it is there. It takes the margin's place, but not its say in how large the pages are.
  private var lookRoom: CGFloat = 0
  /// The usual page as it was when the document was opened. One that is turned stays as large as it is.
  private var openedPage: CGSize?
  /// A wheel that is being turned with Command.
  var wheel: WheelTurn?
  /// The number in the bar, while someone drags it.
  var sizeDrag: SizeDrag?
  private var settling: DispatchWorkItem?
  /// A page someone went to or did something on stays the current one until they scroll, or until it is
  /// out of sight.
  private var chosenPage: Page.ID?
  /// The one that the margin speaks of.
  private var saidPage: Page.ID?
  private var pageSaidAt: TimeInterval = 0
  /// The sheets have their new places, and the paper isn't scrolled yet to where it belongs among them.
  private var isOnItsWay = false
  private var lastTop: CGFloat = 0
  private var isGoingDown = true

  var gesture: (any PointerGesture)? {
    didSet { if gesture == nil, oldValue != nil { onLetGo() } }
  }
  /// The button is up again, and whatever waited for that can be done.
  var onLetGo: () -> Void = {}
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
    model.readingPlace = { [weak self] in self?.readingPlace }
    model.cover = { [pictures] in pictures.cover }
    model.finishCover = { [pictures, weak model] in
      await pictures.updateCover(model?.packet.pages.first)
    }
    pictures.onCover = { [weak model] in model?.coverChanged() }
    pictures.onSheet = { [weak self] id in self?.roughIsReady(id) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
      object: scrollView.contentView)
  }

  /// Puts the document on the desk for the first time.
  public func begin() {
    openedPage = usualPage?.size
    documentChanged(model.packet.everything, moves: false)
    if let place = model.keptPlace { goBack(to: place) }
    model.readNewPages()
    model.readTitles()
    model.readChapters()
    model.readComments()
    followDetails()
  }

  /// What is written down in the settings is offered at once. A name there and the signature in use also say whose
  /// lines are whose, and so which of them are lit.
  private func followDetails() {
    withObservationTracking {
      _ = (model.person.details, model.person.signatures)
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.followDetails()
          self?.handChanged()
        }
      }
    }
  }

  public func end() {
    NotificationCenter.default.removeObserver(self)
    callOffGesture()
    glider.stop()
    flightBeat.stop()
    forgetHand()
    settling?.cancel()
    pictures.stop()
    for layer in pageLayers.values { layer.discard() }
    pageLayers = [:]
    typing.end()
  }

  // MARK: Measures

  var pixels: CGFloat { Self.saidPixels ?? view.window?.backingScaleFactor ?? 2 }
  var viewport: CGSize { scrollView.contentView.bounds.size }
  /// The same with the margin that stands beside it.
  var wholeRoom: CGSize { CGSize(width: viewport.width + scrollView.aside, height: viewport.height) }
  var origin: CGPoint { scrollView.contentView.bounds.origin }
  /// What can be seen, on the desk.
  var visible: CGRect {
    CGRect(origin: origin, size: viewport)
  }
  /// Where the paper is, or where it will be in a moment. Whatever is worked out while it still glides
  /// counts from here.
  var resting: CGPoint {
    glider.isMoving && glider.purpose != .size ? glider.goal : shown.origin
  }
  private var restingView: CGRect { CGRect(origin: resting, size: viewport) }

  func sheet(of page: Page.ID) -> DeskLayout.Sheet? {
    layout.index(of: page).map { layout.sheets[$0] }
  }

  /// The same as it is seen, also while a hand leads the size. What is asked about the view goes by this one.
  func seenSheet(of page: Page.ID) -> DeskLayout.Sheet? {
    let layout = shown.layout
    return layout.index(of: page).map { layout.sheets[$0] }
  }

  /// The size the pages have by a rule, in the window as it is now.
  func zoom(by rule: ZoomRule) -> CGFloat {
    var page = (model.currentPage.flatMap { model.page($0) } ?? model.packet.pages.first)?.size
    var viewport = wholeRoom
    // The size is that of a usual page, and stays the same from page to page.
    if model.isPaged, rule == .page { page = usualPage?.size }
    if rule == .comfortable { page = openedPage ?? usualPage?.size }
    if model.isPaged, rule == .page {
      viewport.height -= DeskLayout.pagedHead + DeskLayout.pagedFoot - 48
    }
    return rule.zoom(
      widest: model.usualWidth * CGFloat(model.columns) + DeskLayout.gap * CGFloat(model.columns - 1),
      page: page ?? .zero, viewport: viewport, margin: marginRoom,
      largeMargin: place.marginWidth > Measure.margin ? place.marginWidth : nil)
  }

  private var usualPage: Page? {
    model.packet.pages.first { abs($0.size.width - model.usualWidth) < 1 } ?? model.packet.pages.first
  }

  /// The right edge of the paper, from the left of what is seen. It may be out of sight.
  var paperEdge: CGFloat { layout.paperRight - origin.x }

  var marginRoom: CGFloat { hasMargin ? place.marginWidth : 0 }

  /// The margin came or went, or is as wide now as a larger window has room for. The pages lie in the middle of what is
  /// left to them, and those that go with the window are as large as that allows.
  ///
  /// - Parameter look: How wide the last look is, or 0 if there is none.
  func giveMargin(_ isOpen: Bool, width: CGFloat, look: CGFloat = 0) {
    let before = (marginRoom, lookRoom)
    (hasMargin, lookRoom) = (isOpen, look)
    if place.marginWidth != width { place.marginWidth = width }
    if (marginRoom, lookRoom) != before, !layout.sheets.isEmpty { viewportChanged() }
  }

  func makeLayout(zoom: CGFloat) -> DeskLayout {
    let plan = LayoutPlan(
      pages: model.faces, usual: model.usualWidth, columns: model.columns, zoom: zoom, viewport: wholeRoom,
      margin: marginRoom, look: lookRoom, isPaged: model.isPaged, isFitted: rule == .page, pixels: pixels,
      stands: camera?.stands == true)
    if let made, made.plan == plan { return made.layout }
    let layout = DeskLayout(
      pages: plan.pages.map { ($0.id, $0.size) }, usual: plan.usual, columns: plan.columns, zoom: plan.zoom,
      viewport: plan.viewport, margin: plan.margin, look: plan.look, isPaged: plan.isPaged, isFitted: plan.isFitted,
      pixels: plan.pixels, stands: plan.stands)
    made = (plan, layout)
    return layout
  }

  /// Everything that decides where the pages lie. The scroll view asks with every letter that is typed, and nearly always
  /// nothing of it is different.
  private struct LayoutPlan: Equatable {
    var pages: [PageFace]
    var usual: CGFloat
    var columns: Int
    var zoom: CGFloat
    var viewport: CGSize
    var margin: CGFloat
    var look: CGFloat
    var isPaged: Bool
    var isFitted: Bool
    var pixels: CGFloat
    var stands: Bool
  }

  /// Whether a part of the paper is out of sight at its side.
  var isWide: Bool { layout.size.width > viewport.width + 0.5 }

  // MARK: What the model says

  public func documentChanged(_ changes: PageChanges, moves: Bool) {
    if faces != model.faces { settleLeadAsItWas() }
    if faces == model.faces, !layout.sheets.isEmpty {
      // Of the pages that stay here one may have come or gone, and they have small pictures as well.
      if changes.isOtherOrder { drawPictures() }
      return marksChanged(on: changes.pages, moves: moves)
    }
    let pages = model.packet.pages
    let facesBefore = faces
    faces = model.faces
    // Someone who goes on at once still means the same page, or the one that took its place, although
    // another may lie in the middle now. New pages may lie there instead of it.
    if !changes.pages.contains(where: { model.page($0) != nil && layout.index(of: $0) == nil }) {
      chosenPage = model.currentPage
    }
    // Turned or added pages are as large as the others were, unless the paper would be wider than its room.
    let next = makeLayout(zoom: layout.sheets.isEmpty || rule.goesWithWidth ? zoom(by: rule) : zoomGoal)
    if next != layout {
      // What was left of a glide is a part of this movement.
      let resting = resting
      glider.stop()
      let wasHere = placeBefore.flatMap { $0.faces == faces && $0.left == resting ? $0.came : nil }
      lay(out: next, keeping: anchor(for: next, from: resting), from: resting, moves: moves)
      // Undo at once leads back to where it was, however much was above it meanwhile.
      if let wasHere { scroll(to: wasHere) }
      placeBefore = (facesBefore, came: resting, left: origin)
    }
    for layer in pageLayers.values {
      guard let page = model.page(layer.id) else { continue }
      let old = layer.page
      if old.look != page.look { turn(layer, from: old, to: page, moves: moves) }
      if old.drawn != page.drawn { showMarks(of: page, moves: moves) }
    }
    drawPictures()
    Task { [pictures] in await pictures.updateCover(pages.first) }
    showVisible()
    handChanged()
  }

  /// The small ones, also of pages that stay here.
  private func drawPictures() {
    pictures.update(model.packet.pages + model.heldPages)
  }

  /// The small pages are shown larger or smaller from now on.
  func pagesSizeChanged() {
    pictures.width = Int(model.pagesSize.thumb * 2)
  }

  /// The pages are the same, and only something on them is different. While someone drags a mark
  /// this happens with every report of the pointer.
  private func marksChanged(on pages: Set<Page.ID>, moves: Bool) {
    let sent = pages.compactMap { model.page($0) }
    // The others stay here, or were deleted.
    let held = sent.count == pages.count ? [] : model.heldPages.filter { pages.contains($0.id) }
    for page in sent + held {
      if let layer = pageLayers[page.id], layer.page.drawn != page.drawn { showMarks(of: page, moves: moves) }
      pictures.markSoon(page)
    }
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
    let (layout, origin) = shown
    guard let layer = pageLayers[page.id], let sheet = layout.index(of: page.id).map({ layout.sheets[$0] }) else {
      return
    }
    layer.showMarks(
      of: page, pixels: pixels * sheet.scale.width * magnified,
      visible: closeUp == nil
        ? part(of: sheet, in: CGRect(origin: origin, size: viewport)) : CGRect(origin: .zero, size: page.size),
      moves: moves)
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

  public func place(besideMargin y: CGFloat) -> (page: Page.ID, height: CGFloat)? {
    // The notes are level with the pages as they are seen.
    let layout = shown.layout
    let y = y + layout.paperTop
    guard let index = layout.nearestPage(to: y) else { return nil }
    let sheet = layout.sheets[index]
    return (sheet.id, sheet.onPage(CGPoint(x: sheet.frame.midX, y: min(max(y, sheet.frame.minY), sheet.frame.maxY))).y)
  }

  public func insert(_ text: String) { typing.insert(text) }
  public func announce(_ words: String) { accessibility.say(words) }

  /// It goes only as far as it has to, and glides there.
  public func revealWithNote(_ page: Page.ID, _ area: CGRect, _ note: NoteTarget) {
    settleLead()
    if isZooming { glider.finish() }
    guard let sheet = sheet(of: page) else { return }
    chosenPage = page
    defer { updatePlace() }
    let place = sheet.onDesk(area)
    let furthest = furthest(with: note, beside: place)
    let top = min(place.minY - 110, furthest + 16)
    let target = CGRect(x: place.minX, y: top, width: place.width, height: place.maxY + 180 - top)
    guard !free.insetBy(dx: 0, dy: 16).contains(target) || !free.contains(place) else { return }
    var point = self.place(toSee: target, isGentle: false)
    point.y = min(point.y, furthest)
    if let index = layout.index(of: page) { point.y = layout.held(point.y, on: index) }
    if point != resting { go(to: point, isGentle: true) }
  }

  /// The furthest that the desk can be scrolled before the note of a place goes under the head of the margin. That is over
  /// the note, and the count of what is further down under it. How high they are depends on what they say.
  private func furthest(with note: NoteTarget, beside place: CGRect) -> CGFloat {
    let (width, scale) = (self.place.marginWidth, margin.textScale)
    let height = margin.notes.first { $0.id == note.id }.map {
      MarginColumn.height(of: $0, isActive: $0.id == margin.active, width: width, textScale: scale)
    }
    let highest = MarginColumn.highest(under: margin.head, width: width, textScale: scale)
    let held = MarginColumn.held(
      among: margin.notes, at: place.midY - layout.paperTop, besides: note.id, under: highest, width: width,
      textScale: scale)
    return place.midY - (height ?? 0) / 2 - layout.paperTop - highest - held
  }

  public func bringOut(_ note: NoteTarget, beside area: CGRect, on page: Page.ID) {
    settleLead()
    guard model.marginIsOpen, margin.targets[note.id] != nil, let index = layout.index(of: page) else { return }
    let furthest = furthest(with: note, beside: layout.sheets[index].onDesk(area))
    let y = layout.held(min(resting.y, furthest), on: index)
    if y < resting.y - 0.5 { go(to: CGPoint(x: resting.x, y: y), isGentle: true) }
  }

  public func typedTextChanged() { typing.takeFromModel() }

  func showBlanks(on id: Page.ID) { pageLayers[id]?.show(litBlanks(on: id)) }

  /// The blanks that are shown on a page now, and how.
  func litBlanks(on id: Page.ID) -> [BlankLayer.Look] {
    let withLine = model.blankWithLine
    return model.blanks(on: id).compactMap { blank in
      let place = BlankPlace(page: id, blank: blank.id)
      let hasLine = withLine == place
      if model.activeBlank == place { return .init(blank: blank, state: .active, hasLine: hasLine) }
      let isPointed = model.pointedNote == .blank(place) || model.pointedByWords == place
      let wash = model.wash(of: blank, at: place, isPointed: isPointed)
      guard wash != .none else { return nil }
      // While somebody goes through them close by, the one in hand stands out.
      return .init(
        blank: blank, state: isPointed ? .pointed : .waiting, isQuiet: camera != nil || wash == .half,
        hasLine: hasLine)
    }
  }

  // MARK: Laying out

  /// What to keep in its place while everything round it changes.
  struct Anchor {
    var page: Page.ID
    var point: CGPoint
    /// Where that is now, from the top left of what is seen.
    var seen: CGPoint
    /// Only its height counts, and the desk isn't moved to the side.
    var staysAcross = false
  }

  /// - Parameter place: Where the desk is taken to be scrolled to. Otherwise it is as it is seen.
  func anchor(at seen: CGPoint, from place: CGPoint? = nil) -> Anchor? {
    let (layout, place) = place.map { (self.layout, $0) } ?? shown
    let point = CGPoint(x: place.x + seen.x, y: place.y + seen.y)
    guard let index = layout.nearestPage(to: point) else { return nil }
    let sheet = layout.sheets[index]
    return Anchor(page: sheet.id, point: sheet.onPage(point), seen: seen)
  }

  /// The place a person reads is in the upper third. At the very top the top is kept.
  func anchorForChange(from place: CGPoint) -> Anchor? {
    guard place.y > 2 else { return nil }
    let before = layout.viewport
    var anchor = anchor(at: CGPoint(x: before.width / 2, y: before.height / 3), from: place)
    anchor?.seen = CGPoint(x: viewport.width / 2, y: viewport.height / 3)
    return anchor
  }

  /// The same when pages come, go or are turned.
  private func anchor(for next: DeskLayout, from place: CGPoint) -> Anchor? {
    guard var anchor = anchorForChange(from: place), let old = layout.index(of: anchor.page)
    else { return nil }
    let sheet = layout.sheets[old]
    func seen(_ y: CGFloat) -> CGFloat { y - place.y }
    // A page that comes into a gap that can be seen takes its place there, and the next one moves down.
    if let index = next.sheets.firstIndex(where: { layout.index(of: $0.id) == nil }) {
      let top =
        layout.sheets.indices.contains(index)
        ? layout.sheets[index].frame.minY
        : (layout.sheets.last?.frame.maxY ?? 0) + DeskLayout.gap * layout.zoom
      if seen(top) >= 0, seen(top) < viewport.height - 160 {
        return .top(of: next.sheets[index], at: seen(top))
      }
    }
    if let same = next.index(of: anchor.page) {
      guard next.sheets[same].size != sheet.size else { return anchor }
      // It was turned. Its top stays, or else as much of it as was read stays over the window.
      if seen(sheet.frame.minY) >= 0 {
        return .top(of: next.sheets[same], at: seen(sheet.frame.minY))
      }
      anchor.point.y *= next.sheets[same].size.height / sheet.size.height
      anchor.staysAcross = true
      return anchor
    }
    // It is gone, and the one after it takes its place. Its top may have been far above the window, but
    // nobody wants to find themselves in the middle of the next page.
    func isThere(_ sheet: DeskLayout.Sheet) -> Bool { next.index(of: sheet.id) != nil }
    if let after = layout.sheets[old...].first(where: isThere) {
      return .top(of: after, at: max(seen(sheet.frame.minY), Self.underHead))
    }
    // The last one leaves the foot of the one before it, where its note stands.
    return layout.sheets[..<old].last(where: isThere).map {
      Anchor(
        page: $0.id, point: .zero, seen: CGPoint(x: 0, y: seen($0.frame.maxY)), staysAcross: true)
    }
  }

  /// A page that begins here leaves room for a note beside the gap above it, under the head of the
  /// margin.
  private static let underHead: CGFloat = 136

  /// - Parameters:
  ///   - place: Where the desk is scrolled to then, if no place on a page says so.
  ///   - start: Where the paper is taken to be, if not where it is.
  func lay(
    out next: DeskLayout, keeping anchor: Anchor?, at place: CGPoint? = nil, from start: CGPoint? = nil, moves: Bool
  ) {
    // Whatever a hand had led to, the desk lies like this now.
    dropLead()
    let (old, before) = (layout, origin)
    let start = start ?? before
    layout = next
    let wasOnItsWay = isOnItsWay
    isOnItsWay = true
    Glide.still {
      scrollView.aside = next.aside
      view.setFrameSize(next.size)
      if let place {
        scroll(to: place)
      } else if let anchor, let index = next.index(of: anchor.page) {
        let point = next.sheets[index].onDesk(anchor.point)
        scroll(
          to: CGPoint(
            x: anchor.staysAcross ? start.x : point.x - anchor.seen.x,
            y: point.y - anchor.seen.y))
      } else {
        scroll(to: old.sheets.isEmpty ? startingPoint : start)
      }
      // Nobody sees the paper go from between two pages to one of them.
      if model.isPaged, !isZooming, pinch == nil { scroll(to: rest(at: origin)) }
    }
    isOnItsWay = wasOnItsWay
    let shift = CGSize(width: origin.x - before.x, height: origin.y - before.y)
    for (id, layer) in pageLayers {
      guard let sheet = sheet(of: id) else { continue }
      let seconds = moves ? Motion.page.seconds : nil
      layer.place(sheet, moving: seconds, scrolledBy: shift)
      if let shadow = shadows[id] {
        guard let seconds else {
          shadow.removeAnimation(forKey: "glide")
          shadow.removeAnimation(forKey: "resize")
          placeShadow(shadow, of: sheet)
          continue
        }
        let frame = PageShadow.frame(around: sheet.frame)
        PageShadow.fit(shadow, around: sheet.frame)
        Glide.resize(shadow, to: CGRect(origin: .zero, size: frame.size), seconds: seconds)
        Glide.move(shadow, to: CGPoint(x: frame.midX, y: frame.midY), scrolledBy: shift, seconds: seconds)
      }
    }
    updatePlace()
    updateMargin()
    laidOutIn = roomNow
    scrollView.showAcross()
    if !isZooming { fittedRoom = room }
  }

  /// What there is for the paper, whether or not there is a bar at the foot.
  var room: CGSize { CGSize(width: wholeRoom.width - marginRoom, height: scrollView.frame.height) }

  /// All that the window has to say about where the pages lie.
  private struct Room: Equatable {
    let whole: CGSize
    let margin: CGFloat
    let look: CGFloat
  }
  private var roomNow: Room { Room(whole: wholeRoom, margin: marginRoom, look: lookRoom) }

  /// Wide paper begins at its left edge.
  var startingPoint: CGPoint { .zero }

  func scroll(to point: CGPoint) {
    let place = within(point)
    let point = CGPoint(
      x: (place.x * pixels).rounded() / pixels, y: (place.y * pixels).rounded() / pixels)
    scrollView.contentView.setBoundsOrigin(point)
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  /// The window got another size, or a bar has come or gone in it.
  func viewportChanged() {
    guard viewport.width > 1, viewport.height > 1, !laysAsItWas else { return }
    if leader != nil {
      // The scroll view asks for many reasons, and nearly always nothing is different. A hand goes on leading then.
      guard laidOutIn != roomNow, !isOnItsWay else { return }
      // The size that it led to is the one that the pages have in the new room.
      settleLead()
    }
    // A size on its way was meant for the room there was.
    if isZooming, rule.follows, roomAtGlide != room { glider.stop() }
    // The bar at the foot takes some room as soon as a page is wider than the window. That is no reason
    // to make all of them smaller.
    let follows = rule.follows && !isZooming && fittedRoom != room
    if follows { fittedRoom = room }
    let next = makeLayout(zoom: follows ? zoom(by: rule) : layout.zoom)
    guard next != layout else { return }
    if closeUp != nil { model.hurry() }
    let anchor = layout.sheets.isEmpty ? nil : anchorForChange(from: origin)
    lay(out: next, keeping: anchor, moves: false)
    showVisible(isResting: false)
    settleSoon()
    overlay.update(self)
    typing.place()
  }

  func pixelsChanged() {
    settleLead()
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
    // Past a window at a time nobody reads, and what comes to rest is drawn then. While the desk is laid out the paper
    // passes places where it doesn't stay, and pages that are in sight would be thrown away there with their pictures.
    if !isOnItsWay { showVisible(isResting: distance < viewport.height * 0.8) }
    // Something else lies under the pointer by then.
    if distance >= viewport.height * 0.8 || model.isPaged && !glider.isMoving || pointed != nil { settleSoon() }
    followPointer()
    showLens()
  }

  /// Says where the paper is to what lies over it. While the paper is still on its way, the notes of the margin are
  /// scrolled to where it is seen.
  func updatePlace() {
    // The pages have their new places already, and the paper is scrolled to where it belongs among them in a moment. What
    // is told now would be another place for no longer than that, and everything beside the paper would be made again.
    guard !isOnItsWay else { return }
    // While a hand leads the size, everything beside the paper is where it will be once the desk is laid out.
    let (shown, origin) = shown
    // The number in the bar runs along with the size that is seen.
    let zoom = Double(shown.zoom * (1 + behind.scale))
    if place.zoom != zoom { place.zoom = zoom }
    // The notes of the margin go along with the paper as it is seen. While its size changes each of them has a way of its
    // own, and their levels have all of that in them.
    let scroll = origin.y - shown.paperTop + (flight?.isStep == true ? 0 : behind.scroll)
    if place.scroll != scroll { place.scroll = scroll }
    let start = max(-(scroll + shown.paperTop), DeskPlace.farthestStart)
    if place.paperStart != start { place.paperStart = start }
    levelMargin()
    if place.paperTop != shown.paperTop { place.paperTop = shown.paperTop }
    if place.aside != shown.aside { place.aside = shown.aside }
    takeForm(in: shown)
    let left = marginLeft(in: shown, scrolled: origin.x)
    let middle = shown.paperMiddle(scrolled: origin.x)
    if place.marginLeft != left || place.paperMiddle != middle {
      place.marginLeft = left
      place.paperMiddle = middle
      onPlaceChange()
    }
    // A command that comes right then must be about the page that is seen, and not about one that was passed.
    updateCurrentPage()
    sayPointed()
  }

  /// Says which page is read. While pages fly by it is said only now and then, because the strip at
  /// the left follows it, and nobody can read along.
  private func updateCurrentPage() {
    defer {
      if saidPage != model.currentPage {
        saidPage = model.currentPage
        updateHead()
      }
    }
    if let page = chosenPage, !isInView(page) {
      chosenPage = nil
      // No command may reach a page that nobody sees, so this is said at once.
      pageSaidAt = 0
    }
    let (layout, origin) = shown
    let current = chosenPage ?? layout.pageRead(scrolled: origin.y).map { layout.sheets[$0].id }
    guard model.currentPage != current else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard chosenPage != nil || now - pageSaidAt > 0.15 else { return settleSoon() }
    pageSaidAt = now
    model.currentPage = current
  }

  /// Whether a page can be seen, or will be in a moment.
  private func isInView(_ page: Page.ID) -> Bool {
    guard let frame = seenSheet(of: page)?.frame else { return false }
    return frame.intersects(CGRect(origin: shown.origin, size: viewport)) || frame.intersects(restingView)
  }

  /// The person scrolls, so nothing else may.
  ///
  /// - Parameter moves: False for fingers that only lie on the trackpad. They stop what moves by itself, and decide
  ///   nothing else.
  func userScrolls(moves: Bool = true) {
    // The Mac speaks of a scroll by nothing in the middle of a pinch as well. Nothing moves by itself then.
    guard moves || leader == nil else { return }
    forgetPlace()
    if moves { takeOver() }
    breakOff()
  }

  /// Someone does something on a page, so that is the one they mean, until they scroll.
  func works(on page: Page.ID) {
    (chosenPage, model.findStart) = (page, nil)
    updateCurrentPage()
  }

  /// Nothing that someone chose or looked for before says any more where they are.
  private func forgetPlace() { (chosenPage, model.findStart) = (nil, nil) }

  /// Ends what moves by itself. Pages on their way to another size get there at once, because
  /// nobody asked for a size in between.
  func breakOff() {
    settleLead()
    stopFlight()
    if glider.purpose == .size { glider.finish() } else { glider.stop() }
    updateCurrentPage()
  }

  /// How far one step of a wheel goes. macOS counts in lines, and says more of them for a wheel
  /// that is turned quickly, but less than one for a slow step.
  private static let wheelStep: CGFloat = 48

  func turnWheel(_ event: NSEvent) {
    func way(_ lines: CGFloat, _ room: CGFloat) -> CGFloat {
      guard lines != 0 else { return 0 }
      let distance = min(max(abs(lines), 1) * Self.wheelStep, room * 0.8)
      return lines > 0 ? -distance : distance
    }
    step(
      across: way(event.scrollingDeltaX, viewport.width),
      down: way(event.scrollingDeltaY, viewport.height))
  }

  /// One step of a wheel or a key. The paper glides there, and goes on gliding with the next one, so
  /// that quick steps add up.
  func step(across: CGFloat = 0, down: CGFloat) {
    if turnPages(across: across, down: down) { return }
    let goesOn = glider.isMoving && glider.purpose == .step
    // What was done between two steps may have chosen a page.
    if goesOn { forgetPlace() } else { userScrolls() }
    let start = resting
    let end = within(CGPoint(x: start.x + across, y: start.y + down))
    guard goesOn || end != origin else { return }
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
        // This may be left from a scroll before. While a hand leads, nothing has come to rest.
        guard self?.leader == nil else { return }
        self?.showVisible()
        self?.showPointer()
        self?.comeToRest()
      }
    }
    settling = work
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(90), execute: work)
  }

  // MARK: Drawing what can be seen

  /// - Parameter isResting: False while things move too quickly for sharp pictures to be worth it.
  func showVisible(isResting: Bool = true) {
    // While a hand leads the size, more or less of the desk is seen than it is scrolled to. Its print is asked for by
    // `followPrint` then, at the size that is seen, and here every page only gets its paper.
    let visible = seenOfDesk
    let isResting = isResting && lead == nil
    defer { followPrint() }
    // One more window in each direction has its paper ready, and where it is going a little more.
    let reach = visible.height
    let pinned = closeUp?.pages.compactMap { layout.index(of: $0) } ?? []
    // What is seen on the way to somewhere stays until the paper is there, and so does what somebody comes back to.
    let way = flight?.reach.union(visible) ?? visible
    let kept = Set(camera?.kept.compactMap { layout.index(of: $0) } ?? [])
    let near = Set(pinned).union(kept).union(
      layout.pages(
        from: way.minY - reach * (isGoingDown ? 0.6 : 1.2),
        to: way.maxY + reach * (isGoingDown ? 1.2 : 0.6)))
    let around = layout.pages(from: way.minY - reach * 1.2, to: way.maxY + reach * 1.2)
    pictures.see(layout.pages(from: visible.minY, to: visible.maxY), in: .desk)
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
        let known = pageLayers[sheet.id]
        let layer = known ?? add(page, sheet)
        // While the paper is laid out again, a page can still be waiting to be turned. Drawn now, it would be taken for
        // one that has been turned already. All of them are drawn once that is done.
        guard isResting, layer.page.look == page.look else {
          if known == nil { layer.coverWords(pixels: pixels * sheet.scale.width * magnified) }
          continue
        }
        if let far = camera?.farSize(of: sheet.id, pixels: self.pixels) { layer.keepFar(far) }
        // A page that is only kept for the way back stays as it is.
        let isNext = camera?.next?.page == sheet.id
        guard !kept.contains(index) || pinned.contains(index) || around.contains(index) || isNext else { continue }
        model.texts.read(page)
        let seen = part(of: sheet, in: visible)
        let isPinned = pinned.contains(index)
        let whole = CGRect(origin: .zero, size: sheet.size)
        layer.sharpen(
          for: sheet, pixels: pixels, visible: isPinned ? whole : seen,
          ahead: isPinned ? whole : part(of: sheet, in: visible.insetBy(dx: -reach * 0.3, dy: -reach * 0.7)),
          kept: flight.map { part(of: sheet, in: $0.reach) } ?? .zero,
          next: isNext ? camera?.next?.area ?? .zero : .zero,
          isUrgent: sheet.frame.intersects(visible))
        layer.showMarks(
          of: page, pixels: pixels * sheet.scale.width * magnified,
          visible: closeUp == nil ? seen : CGRect(origin: .zero, size: page.size), moves: false)
        // Nobody is close any more, and the page is as sharp as it was before.
        if camera == nil, flight == nil { layer.dropFar() }
      }
    }
  }

  /// Lets the print and the marks of all pages in sight follow a hand that leads their size. It costs next to nothing
  /// if there is nothing to do, and is called with every picture of the screen.
  func followPrint() {
    guard let lead else { return }
    // What is seen is the desk as it will be laid out, so these are the very pictures that the pages have at rest.
    let seen = CGRect(origin: lead.end, size: lead.next.viewport)
    for index in lead.next.pages(from: seen.minY, to: seen.maxY) {
      let sheet = lead.next.sheets[index]
      guard sheet.frame.intersects(seen), let layer = pageLayers[sheet.id] else { continue }
      let page = model.packet.pages[index]
      guard layer.page.look == page.look else { continue }
      layer.follow(page, sheet, pixels: pixels, visible: part(of: sheet, in: seen))
    }
  }

  private func add(_ page: Page, _ sheet: DeskLayout.Sheet) -> PageLayer {
    let layer = PageLayer(page, painter: painter)
    layer.show(page, rough: pictures.sheet(of: page))
    place(layer, sheet)
    if DarkPaper.isOn { layer.paper.filters = DarkPaper.filters() }
    view.pages.addSublayer(layer.paper)
    pageLayers[page.id] = layer
    if model.wordSelection != nil || model.find.isOpen || model.hiding != nil || !model.differences.isEmpty {
      overlay.update(self)
    }
    let shadow = PageShadow.layer()
    placeShadow(shadow, of: sheet)
    view.shadows.addSublayer(shadow)
    shadows[page.id] = shadow
    showBlanks(on: page.id)
    return layer
  }

  private func roughIsReady(_ id: Page.ID) {
    guard let layer = pageLayers[id], let page = model.page(id) else { return }
    Glide.still { layer.show(page, rough: pictures.sheet(of: page)) }
  }

  /// What can be seen of a page, in its own points from its top left.
  func seen(of sheet: DeskLayout.Sheet) -> CGRect { part(of: sheet, in: visible) }

  func part(of sheet: DeskLayout.Sheet, in area: CGRect) -> CGRect {
    let part = sheet.frame.intersection(area)
    guard !part.isNull else { return .zero }
    return CGRect(
      x: (part.minX - sheet.frame.minX) / sheet.scale.width,
      y: (part.minY - sheet.frame.minY) / sheet.scale.height,
      width: part.width / sheet.scale.width, height: part.height / sheet.scale.height)
  }

  /// Whether everything that can be seen is as sharp as it gets, at the size that it is seen at.
  public var isSharp: Bool {
    let (layout, origin) = shown
    let visible = CGRect(origin: origin, size: lead == nil ? viewport : layout.viewport)
    return layout.pages(from: visible.minY, to: visible.maxY).allSatisfy {
      // Of two pages side by side, one can be out of sight beside the window.
      !layout.sheets[$0].frame.intersects(visible) || pageLayers[layout.sheets[$0].id]?.isSharp == true
    }
  }

  // MARK: Where someone left off

  /// A line in the upper third, where people read. Nil at the very top, where every document begins.
  var readingPlace: WorkState.Place? {
    guard shown.origin.y > 2,
      let here = anchor(at: CGPoint(x: viewport.width / 2, y: viewport.height / 3)),
      let sheet = sheet(of: here.page)
    else { return nil }
    return WorkState.Place(page: here.page, depth: sheet.size.height - here.point.y)
  }

  private func goBack(to place: WorkState.Place) {
    guard let sheet = sheet(of: place.page) else { return }
    let line = sheet.onDesk(CGPoint(x: 0, y: sheet.size.height - place.depth))
    scroll(to: CGPoint(x: origin.x, y: line.y - viewport.height / 3))
  }

  // MARK: Going somewhere

  public func reveal(_ page: Page.ID, _ area: CGRect?, isGentle: Bool) {
    settleLead()
    if isZooming { glider.finish() }
    guard let sheet = sheet(of: page) else { return }
    chosenPage = page
    defer { updatePlace() }
    guard let area else {
      let top = layout.index(of: page).map(layout.top) ?? 0
      return go(to: CGPoint(x: resting.x, y: top), isGentle: isGentle)
    }
    let target = sheet.onDesk(area)
    guard !isSeen(target) else { return }
    var point = place(toSee: target, isGentle: isGentle)
    if let index = layout.index(of: page) { point.y = layout.held(point.y, on: index) }
    if point != resting { go(to: point, isGentle: isGentle) }
  }

  /// Brings the caret into view, and no further than it has to. Typing isn't going somewhere, unless
  /// the person has scrolled away.
  ///
  /// - Parameter glides: Typing is followed at once. What moves by itself is seen moving.
  func keepInView(_ caret: CGRect, glides: Bool = false) {
    var caret = caret
    if lead != nil {
      // It was measured on the desk before that is laid out as it is seen.
      caret = ledPlace(of: caret).offsetBy(dx: -origin.x, dy: -origin.y)
      settleLead()
      caret = caret.offsetBy(dx: origin.x, dy: origin.y)
    }
    let target = caret.insetBy(dx: -2, dy: -2)
    guard !isZooming, !isSeen(target) else { return }
    // From close by, the end of a long line lies out of view. The paper goes along with the caret by the least
    // movement, wherever it is taken to, and leaves it room to go on.
    let isClose = camera != nil
    let isNear = isClose || restingView.insetBy(dx: 0, dy: -2 * target.height).intersects(target)
    go(
      to: place(toSee: target, isGentle: !isNear, ahead: isClose ? Camera.beforeCaret : 24), isGentle: glides)
  }

  /// What can be seen of the paper beside the margin, once it has come to rest.
  var free: CGRect { besideMargin(restingView) }

  private func besideMargin(_ view: CGRect) -> CGRect {
    var free = view
    free.size.width = min(free.width, shown.layout.marginLeft(scrolled: view.minX))
    return free
  }

  public func sees(_ page: Page.ID) -> Bool {
    guard let frame = seenSheet(of: page)?.frame else { return false }
    let part = frame.intersection(free)
    // As much of it as someone would be shown of its beginning.
    return !part.isNull && part.height >= min(frame.height, 90)
  }

  /// A part of it is enough, if it is large enough to say what it is a part of.
  public func sees(_ page: Page.ID, _ area: CGRect) -> Bool {
    guard let target = seenSheet(of: page)?.onDesk(area) else { return false }
    let seen = CGRect(origin: shown.origin, size: viewport)
    if isSeen(target), seen == restingView { return true }
    return [restingView, seen].allSatisfy { view in
      let part = besideMargin(view).intersection(target)
      return !part.isNull && part.height >= min(target.height / 2, 40) && part.width >= min(target.width / 2, 40)
    }
  }

  public var seesSelectedWords: Bool {
    model.selectedLetters.contains { page, letters in
      guard let sheet = seenSheet(of: page.id), let text = model.texts.text(on: page) else {
        return false
      }
      return text.areas(of: letters, except: page.blackAreas).contains {
        sheet.onDesk($0).intersects(free)
      }
    }
  }

  /// Whether a place can be seen well enough, so that the page stays where it is. Of something
  /// small that is all of it, and of something large a good part of what the window has room for.
  func isSeen(_ target: CGRect) -> Bool {
    let free = free
    let seen = target.intersection(free)
    guard !seen.isNull else { return false }
    // Of something tall more than a sliver at the side.
    if seen.height >= free.height / 2, seen.width >= min(target.width / 2, 40) { return true }
    func size(_ rect: CGRect) -> CGFloat {
      rect.isNull ? 0 : max(rect.width, 1) * max(rect.height, 1)
    }
    var most = target
    most.size.width = min(target.width, free.width)
    return size(seen) / size(most) >= (target.height < 60 ? 0.95 : 0.5)
  }

  /// Where to scroll. Someone who goes somewhere sees it in the upper half of the window, and what
  /// is typed or moved by the arrow keys comes just into view, so that it can be followed.
  ///
  /// - Parameter ahead: How much is seen beside what comes just into view, in the direction it went.
  private func place(toSee target: CGRect, isGentle: Bool, ahead: CGFloat = 24) -> CGPoint {
    let free = free
    var point = resting
    let room = CGRect(x: free.minX, y: free.minY + 16, width: free.width, height: max(free.height - 32, 1))
    if target.minY < room.minY || target.maxY > room.maxY {
      if isGentle || target.height > room.height {
        point.y = target.midY - free.height * 0.38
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
        point.x += target.minX < free.minX ? target.minX - free.minX - ahead : target.maxX - free.maxX + ahead
      }
    }
    return point
  }

  func go(to point: CGPoint, isGentle: Bool) {
    settleLead()
    let point = rest(at: point)
    guard isGentle, !Glide.reducesMotion else {
      glider.stop()
      return scroll(to: point)
    }
    glider.go(
      .place, from: origin, to: point, seconds: Motion.travel.seconds,
      on: view.window?.screen
    ) { [weak self] point in self?.scroll(to: point) }
  }
}

extension DeskController.Anchor {
  fileprivate static func top(of sheet: DeskLayout.Sheet, at y: CGFloat) -> Self {
    .init(
      page: sheet.id, point: CGPoint(x: 0, y: sheet.size.height), seen: CGPoint(x: 0, y: y),
      staysAcross: true)
  }
}
