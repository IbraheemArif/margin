import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// An open document as it lies in the window: the desk, and over it the pages at the left, the
/// margin and messages.
@MainActor
final class DocumentStage: NSView {
  let model: DocumentModel
  let desk: DeskController
  private let strip: OverlayHost<StripPart>
  private let margin: OverlayHost<MarginPart>
  private let yours: OverlayHost<YoursPart>
  private let messages: OverlayHost<MessagePart>
  let grid: OverlayHost<GridBesideLook>
  /// How high the question over all pages is while some are picked there.
  private let gridHead: GridHead
  /// These two belong to the window, and stay when the document goes.
  weak var bar: OverlayHost<BarPart>?
  weak var toolbar: OverlayHost<ToolbarPart>?
  let carrier = Carrier()

  init(_ model: DocumentModel, _ state: WindowState) {
    self.model = model
    let desk = DeskController(model)
    self.desk = desk
    let escape: () -> Void = { [weak desk] in desk?.escape() }
    strip = OverlayHost(
      StripPart(model: model, pictures: desk.pictures, carrier: carrier), onEscape: escape)
    margin = OverlayHost(
      MarginPart(model: model, state: desk.margin, place: desk.place) { [weak desk] in desk?.point(to: $0) },
      onEscape: escape)
    yours = OverlayHost(YoursPart(model: model), onEscape: escape)
    messages = OverlayHost(MessagePart(state: state), onEscape: escape)
    let head = GridHead()
    gridHead = head
    grid = OverlayHost(
      GridBesideLook(model: model, grid: GridPart(model: model, pictures: desk.pictures) { head.height = $0 }),
      onEscape: { [weak model] in model?.escapeGrid() })
    super.init(frame: .zero)
    addSubview(desk.scrollView)
    // Between the paper and the scrollers, so that scrolling over the margin scrolls the paper and
    // the scroller is never hidden.
    desk.scrollView.addSubview(
      margin, positioned: .below, relativeTo: desk.scrollView.verticalScroller)
    strip.takesAll = true
    yours.takesAll = true
    strip.takesKeyboard = true
    grid.takesKeyboard = true
    messages.scrollsThrough = desk.scrollView
    // What is said about pages is also for whoever has all of them before them.
    for part in [strip, yours, grid, messages] as [NSView] { addSubview(part) }
    carrier.stage = self
    desk.onPlaceChange = { [weak self] in self?.placeParts() }
    gridHead.onChange = { [weak self] in self?.placeParts() }
    desk.onCloseUp = { [weak self] isClose in
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.25
        guard let self else { return }
        // One that stands alone is beside all of it, and can stay.
        self.margin.animator().alphaValue = isClose && !self.desk.place.marginStands ? 0 : 1
      }
    }
    // While the paper comes close, the margin and the messages have their new places at once and are seen coming.
    desk.onFlight = { [weak self] margin, middle, seconds in
      guard let self else { return }
      self.margin.layer.map { Glide.slide($0, from: margin, seconds: seconds) }
      self.messages.layer.map { Glide.slide($0, from: middle, seconds: seconds) }
    }
    // What opens the margin may come while a button is held on the paper, which must not go aside then.
    desk.onLetGo = { [weak self] in self?.needsLayout = true }
    desk.onLeave = { [weak self] backwards in
      if let self { self.goOn(from: self.desk.view, backwards: backwards) }
    }
    desk.onLastEscape = { [weak state] in state?.messages.endShown(nil) }
    takeFiles()
    followSides()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override var isFlipped: Bool { true }

  /// Whether the pages, the saved things and the margin, if it is open, leave enough for a page of half its size. A very
  /// wide one is scrolled in any case.
  private func leftHasRoom(margin: CGFloat) -> Bool {
    let paper = min(model.usualWidth, 792) * ZoomRule.leastBesideOthers + DeskLayout.leastDesk
    return bounds.width >= model.pagesSize.strip + SavedColumn.width + paper + (model.marginIsOpen ? margin : 0)
  }

  override func layout() {
    super.layout()
    let size = PagesSize.fitting(window?.frame.size ?? bounds.size)
    if model.pagesSize != size {
      model.pagesSize = size
      desk.pagesSizeChanged()
    }
    let marginWidth = Measure.margin(in: window?.contentView?.bounds.size ?? bounds.size)
    let hasRoom = leftHasRoom(margin: marginWidth)
    if model.leftHasRoom != hasRoom { model.leftHasRoom = hasRoom }
    var open = wanted
    if desk.isHeld, let was = laidOut?.open { open.margin = was.margin }
    let before = left
    let seen = (
      paper: before + desk.paperEdge, margin: before + desk.place.marginLeft, middle: before + desk.place.paperMiddle,
      zoom: desk.currentLayout.zoom
    )
    let stripWidth = open.pages ? size.strip : 0
    left = stripWidth + (open.yours ? SavedColumn.width : 0)
    let beside = CGRect(x: left, y: 0, width: max(bounds.width - left, 1), height: bounds.height)
    if desk.scrollView.frame != beside { desk.scrollView.frame = beside }
    if desk.place.left != left { desk.place.left = left }
    desk.giveMargin(open.margin, width: marginWidth, look: open.look ? LastLook.width(besideMargin: marginWidth) : 0)
    strip.frame = CGRect(x: 0, y: 0, width: size.strip, height: bounds.height)
    // While it is still seen going it stays where it was.
    if open.yours { yours.frame = CGRect(x: stripWidth, y: 0, width: SavedColumn.width, height: bounds.height) }
    grid.frame = bounds
    placeParts()
    let was = laidOut?.open
    show(strip, open.pages, was: was?.pages) { $0.laidOut?.open.pages == true }
    show(yours, open.yours, was: was?.yours) { $0.laidOut?.open.yours == true }
    // What gives its room back to the paper goes quicker than what takes it.
    let seconds = (was.map(open.hasMore) == false ? Motion.shut : .slip).seconds
    showMargin(open.margin, was: was?.margin, seconds)
    // Everything has its place already. Only what one sees of the paper still comes from where it was, unless the pages
    // have another size now, or the window has.
    if let was, was != open, laidOut?.size == bounds.size, seen.zoom == desk.currentLayout.zoom {
      let paper = seen.paper - left - desk.paperEdge
      desk.scrollView.layer.map { Glide.slide($0, from: paper, seconds: seconds) }
      // Wide paper stays where it is, and only what lies at its side comes or goes.
      margin.layer.map { Glide.slide($0, from: seen.margin - left - desk.place.marginLeft - paper, seconds: seconds) }
      messages.layer.map { Glide.slide($0, from: seen.middle - left - desk.place.paperMiddle, seconds: seconds) }
    }
    laidOut = (open, bounds.size)
  }

  /// What is seen at the sides of the paper.
  private struct Sides: Equatable {
    var pages: Bool
    var yours: Bool
    var margin: Bool
    /// The last look lies where the margin does.
    var look: Bool

    func hasMore(than other: Sides) -> Bool {
      pages && !other.pages || yours && !other.yours || margin && !other.margin || look && !other.look
    }
  }

  private var wanted: Sides {
    Sides(
      pages: model.pagesAreSeen, yours: model.yoursIsOpen, margin: model.marginIsOpen, look: model.sheet?.isLook == true
    )
  }

  /// How it was when everything was laid out last.
  private var laidOut: (open: Sides, size: CGSize)?

  /// The margin comes and goes while the paper slides to its place. What it takes or gives back is there at once.
  private func showMargin(_ isOpen: Bool, was wasOpen: Bool?, _ seconds: Double) {
    guard wasOpen != isOpen else { return }
    guard wasOpen != nil, let layer = margin.layer else {
      margin.isHidden = !isOpen
      return
    }
    // The keys don't stay in something that nobody sees.
    if !isOpen, let first = window?.firstResponder as? NSView, first.isDescendant(of: margin) { desk.takeKeyboard() }
    let start: Float? = margin.isHidden ? 0 : nil
    margin.isHidden = false
    Glide.fade(layer, of: margin, from: start, to: isOpen ? 1 : 0, seconds: seconds) { [weak self] in
      if let self, self.laidOut?.open.margin != true { self.margin.isHidden = true }
    }
  }

  /// A part at the left comes and goes softly. What it takes or gives back is there at once.
  ///
  /// - Parameter isStillOpen: Asked once it has gone, because it may have been opened again meanwhile.
  private func show<Content>(
    _ part: OverlayHost<Content>, _ isOpen: Bool, was wasOpen: Bool?,
    isStillOpen: @escaping @MainActor (DocumentStage) -> Bool
  ) {
    guard wasOpen != isOpen else { return }
    part.takesAll = isOpen
    // Nobody could see any more what the keys do there.
    if !isOpen, (window?.firstResponder as? NSView)?.isDescendant(of: part) == true { desk.takeKeyboard() }
    guard wasOpen != nil else {
      part.isHidden = !isOpen
      return
    }
    let start: Float? = part.isHidden ? 0 : nil
    part.isHidden = false
    guard let layer = part.layer else { return }
    Glide.fade(layer, of: part, from: start, to: isOpen ? 1 : 0, seconds: (isOpen ? Motion.hover : .press).seconds) {
      [weak self] in
      if let self, !isStillOpen(self) { part.isHidden = true }
    }
  }

  /// Where the desk begins, right of the pages and of what was saved.
  private(set) var left = PagesSize.usual.strip

  /// Lays everything out again when something at the sides opens or closes.
  private func followSides() {
    withObservationTracking {
      _ = wanted
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        // Much of what is done on the pages is asked for it, and hardly any of it opens or closes something.
        if self.laidOut?.open != self.wanted { self.needsLayout = true }
        self.followSides()
      }
    }
  }

  /// Puts the margin and messages where the paper is now.
  func placeParts() {
    let place = desk.place
    let height = bounds.height
    func put(_ view: NSView, _ frame: CGRect) { if view.frame != frame { view.frame = frame } }
    put(
      margin,
      CGRect(
        x: place.marginLeft - Measure.arrowReach, y: 0, width: Measure.arrowReach + place.marginWidth, height: height)
    )
    // While pages are picked they lie under the question, which they would cover otherwise.
    let middle = gridHead.height > 0 ? bounds.midX : left + place.paperMiddle
    put(messages, CGRect(x: middle - 300, y: gridHead.height, width: 600, height: 260))
  }

  @MainActor private final class GridHead {
    var height: CGFloat = 0 {
      didSet { if height != oldValue { onChange() } }
    }
    var onChange: () -> Void = {}
  }

  // MARK: The keyboard

  /// Whether the keyboard is in the small pages at the left.
  var isInStrip: Bool { (window?.firstResponder as? NSView).map(isStrip) == true }

  func isStrip(_ view: NSView) -> Bool { view.isDescendant(of: strip) }

  /// Whether a press there is on a button among the small pages, and not on one of them.
  func isStripButton(at point: CGPoint) -> Bool { strip.takesAll && strip.hasButton(at: point) }

  /// The same for all pages at a glance.
  var isInGrid: Bool { (window?.firstResponder as? NSView).map(isGrid) == true }
  func isGrid(_ view: NSView) -> Bool { view.isDescendant(of: grid) }
  /// Over them a wheel doesn't scroll the paper that nobody sees.
  func gridIsOver(_ isOver: Bool) { messages.scrollsThrough = isOver ? nil : desk.scrollView }
  /// What takes the keys in it, which is one of SwiftUI's own views, and not a field beside them.
  var gridKeys: NSView { grid.keyPlaces.first { !($0 is NSTextField) } ?? grid }
  /// Among small pages, wherever they lie, Delete and Select All are about pages. In a field there they are about letters.
  var isAmongPages: Bool { (isInStrip || isInGrid) && !(window?.firstResponder is NSText) }
  /// Opens them if they are closed, or if the column of saved things lies in their place.
  func goToStrip() {
    if !model.pagesAreSeen { model.switchPages() }
    needsLayout = true
    layoutSubtreeIfNeeded()
    window?.makeFirstResponder(strip.keyPlaces.first ?? strip)
  }

  /// The parts of the window in the order Tab goes through them.
  private var parts: [(view: NSView, isStop: Bool)] {
    let bar =
      (toolbar.map { [($0 as NSView, $0.isStop)] } ?? []) + (bar.map { [($0 as NSView, $0.isStop)] } ?? [])
    // Nothing that lies under all pages has a use for the keys then.
    if model.gridIsOpen { return [(grid, true), (messages, messages.isStop)] + bar }
    return [
      (desk.view, true), (strip, strip.isStop && strip.takesAll), (yours, yours.isStop && yours.takesAll),
      (margin, margin.isStop && !margin.isHidden), (messages, messages.isStop),
    ] + bar
  }

  /// SwiftUI goes round and round within each of its views. Where there is nothing more in one of
  /// them, this leads to the next part. Returns false if SwiftUI has another place for the keyboard.
  func tab(backwards: Bool) -> Bool {
    guard let first = window?.firstResponder as? NSView,
      let part = parts.first(where: { first.isDescendant(of: $0.view) })?.view, part !== desk.view
    else { return false }
    // An input method may have a use for it.
    if (first as? NSTextView)?.hasMarkedText() == true { return false }
    let places = part.keyPlaces
    let here = places.firstIndex { first.isDescendant(of: $0) }
    if let here, places.indices.contains(here + (backwards ? -1 : 1)) { return false }
    goOn(from: part, backwards: backwards)
    return true
  }

  private func goOn(from part: NSView, backwards: Bool) {
    let parts = backwards ? parts.reversed() : parts
    guard let here = parts.firstIndex(where: { $0.view === part }) else { return }
    let next =
      (parts[(here + 1)...] + parts[..<here]).first { $0.isStop }?.view ?? (model.gridIsOpen ? grid : desk.view)
    // A text that was left for a field in the bar still waits, and goes on.
    if next === desk.view { return desk.takeKeyboard() }
    let places = next.keyPlaces
    window?.makeFirstResponder((backwards ? places.last : places.first) ?? next)
  }

  func begin() {
    layoutSubtreeIfNeeded()
    desk.begin()
    placeParts()
  }

  // MARK: VoiceOver

  /// All pages at a glance lie over everything else, so nothing else is found then. Under one of our sheets nothing is.
  override func accessibilityChildren() -> [Any]? {
    if model.sheet != nil { return [] }
    return model.gridIsOpen ? [grid, messages] : super.accessibilityChildren()
  }

  // MARK: Carrying pages out of the window

  /// Whether the pointer is over something else than this window: Finder, the Dock, or the desktop.
  /// Before that the pages stay in the hand, and can come back to the strip.
  func hasLeft(at point: NSPoint) -> Bool {
    window.map { carrier.windowUnder(point) != $0.windowNumber } ?? false
  }

  /// What hangs under the pointer: the page as it leaves, and never what is under its black.
  static func picture(of page: Page, on sheet: CGImage, _ size: CGSize) -> NSImage {
    NSImage(size: size, flipped: false) { area in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      context.draw(sheet, in: area)
      context.scaleBy(x: area.width / page.size.width, y: area.height / page.size.height)
      page.drawMarks(in: context)
      return true
    }
  }

  /// Hands pages to the Mac's own dragging, so that Finder and other apps can take them.
  ///
  /// - Parameter place: Where the pointer is, from the top left of the strip.
  func carryOut(_ ids: [Page.ID], to place: CGPoint) -> Bool {
    guard let window, hasLeft(at: window.convertPoint(toScreen: strip.convert(place, to: nil)))
    else { return false }
    let pages = model.pagesAsSeen(ids)
    if let onHandOver = carrier.onHandOver {
      onHandOver(pages)
      return true
    }
    guard let event = NSApp.currentEvent, event.type == .leftMouseDragged else { return false }
    // Whatever was wrong with the last copy, this is another one.
    model.unsay(DocumentModel.noCopy)
    guard !pages.isEmpty else { return false }
    let items = pages.map { page -> NSDraggingItem in
      let promise = PagePromise.provider(for: model.order(for: page)) { [weak model] outcome in
        model?.say(outcome, of: page.id)
      }
      let item = NSDraggingItem(pasteboardWriter: promise)
      let size = CGSize(
        width: model.pagesSize.thumb, height: model.pagesSize.thumb * page.size.height / page.size.width)
      let place = convert(event.locationInWindow, from: nil)
      item.setDraggingFrame(
        CGRect(
          x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width,
          height: size.height),
        contents: desk.pictures.sheet(of: page).map { Self.picture(of: page, on: $0, size) })
      return item
    }
    let session = beginDraggingSession(with: items, event: event, source: self)
    session.animatesToStartingPositionsOnCancelOrFail = true
    return true
  }
}

extension NSView {
  /// Everything in this view that the keyboard can go to, in order.
  var keyPlaces: [NSView] {
    subviews.flatMap { view in
      view.canBecomeKeyView && view.acceptsFirstResponder ? [view] : view.keyPlaces
    }
  }
}

extension DocumentStage: NSDraggingSource {
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    context == .outsideApplication ? .copy : []
  }

  func draggingSession(
    _ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation
  ) {
    // The strip never hears that the button was let go, because the Mac had the pointer.
    guard let window,
      let up = NSEvent.mouseEvent(
        with: .leftMouseUp, location: window.convertPoint(fromScreen: point), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    else { return }
    strip.mouseUp(with: up)
  }
}

/// Lets the strip reach the stage it lies on, which is made after it.
@MainActor
final class Carrier {
  weak var stage: DocumentStage?
  /// The number of the window that lies on top at a place on the screen, of this app or another.
  var windowUnder: (NSPoint) -> Int = {
    NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0)
  }
  /// Tools for developers take the pages here, so that the Mac has nothing to drag.
  var onHandOver: (([Page]) -> Void)?
}

extension DocumentModel {
  func point(to target: NoteTarget?) {
    guard pointedNote != target else { return }
    pointedNote = target
    desk?.handChanged()
  }
}

/// All pages at a glance, which make room for the last look, so that every page that goes out can be seen beside it.
struct GridBesideLook: View {
  let model: DocumentModel
  let grid: GridPart
  @State private var window = CGSize.zero
  @Themed private var theme

  var body: some View {
    let isLooking = model.sheet?.isLook == true
    grid
      .contentMargins(.trailing, isLooking ? LastLook.width(besideMargin: Measure.margin(in: window)) : 0)
      .animation(theme.animation(.slip), value: isLooking)
      .onGeometryChange(for: CGSize.self, of: { $0.size }) { window = $0 }
  }
}
