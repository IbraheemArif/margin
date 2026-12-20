import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// An open document as it lies in the window: the desk, and over it the pages at the left, the
/// margin, the tray and what is in the air between them.
@MainActor
final class DocumentStage: NSView {
  let model: DocumentModel
  let desk: DeskController
  private let strip: OverlayHost<StripPart>
  private let margin: OverlayHost<MarginPart>
  private let yours: OverlayHost<YoursPart>
  private let yoursSwitch: OverlayHost<YoursSwitchPart>
  private let tray: OverlayHost<TrayPart>
  private let messages: OverlayHost<MessagePart>
  let grid: OverlayHost<GridPart>
  /// It belongs to the window, and stays when the document goes.
  weak var bar: OverlayHost<BarPart>?
  private let flights: OverlayHost<FlightsView>
  let carrier = Carrier()
  /// The room a tool's options need above the tray, and its shadow under it.
  private static let trayRoom = CGSize(width: 900, height: 230)

  init(_ model: DocumentModel, _ state: WindowState) {
    self.model = model
    let desk = DeskController(model)
    self.desk = desk
    let escape: () -> Void = { [weak desk] in desk?.escape() }
    strip = OverlayHost(
      StripPart(model: model, pictures: desk.pictures, carrier: carrier), onEscape: escape)
    margin = OverlayHost(
      MarginPart(model: model, state: desk.margin, place: desk.place), onEscape: escape)
    yours = OverlayHost(YoursPart(model: model), onEscape: escape)
    yoursSwitch = OverlayHost(YoursSwitchPart(model: model), onEscape: escape)
    tray = OverlayHost(TrayPart(model: model), onEscape: escape)
    messages = OverlayHost(MessagePart(state: state), onEscape: escape)
    flights = OverlayHost(
      FlightsView(flights: desk.flights, place: desk.place) { [unowned desk] in desk.paperTop })
    grid = OverlayHost(GridPart(model: model), onEscape: { [weak model] in model?.escapeGrid() })
    super.init(frame: .zero)
    addSubview(desk.scrollView)
    // Between the paper and the scrollers, so that scrolling over the margin scrolls the paper and
    // the scroller is never hidden.
    desk.scrollView.addSubview(
      margin, positioned: .below, relativeTo: desk.scrollView.verticalScroller)
    strip.takesAll = true
    yours.takesAll = true
    yoursSwitch.takesAll = true
    strip.takesKeyboard = true
    grid.takesKeyboard = true
    // The tray lies where the pointer often rests, and must not be a hole in the page.
    tray.scrollsThrough = desk.scrollView
    messages.scrollsThrough = desk.scrollView
    // What is said about pages is also for whoever has all of them before them.
    for part in [flights, strip, yoursSwitch, yours, tray, grid, messages] as [NSView] { addSubview(part) }
    carrier.stage = self
    desk.onPlaceChange = { [weak self] in self?.placeParts() }
    desk.onCloseUp = { [weak self] isClose in
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.25
        self?.margin.animator().alphaValue = isClose ? 0 : 1
      }
    }
    desk.covers = { [weak self] in self?.tray.covered ?? [] }
    desk.onLeave = { [weak self] backwards in
      if let self { self.goOn(from: self.desk.view, backwards: backwards) }
    }
    desk.onLastEscape = { [weak state] in state?.endShown(nil) }
    takeFiles()
    followYours()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    let hasRoom = bounds.width >= Self.roomForYours
    if model.yoursHasRoom != hasRoom { model.yoursHasRoom = hasRoom }
    let isOpen = model.yoursIsOpen
    // In a small window the column takes the place of the pages, so that the paper keeps its size.
    let stripWidth = isOpen && !hasRoom ? 0 : Measure.strip
    let before = left
    let seen = (middle: before + desk.place.paperMiddle, zoom: desk.currentLayout.zoom)
    left = stripWidth + (isOpen ? SavedColumn.width : 0)
    let beside = CGRect(x: left, y: 0, width: max(bounds.width - left, 1), height: bounds.height)
    if desk.scrollView.frame != beside { desk.scrollView.frame = beside }
    if left != before { desk.roomChanged(by: before - left) }
    let foot: CGFloat = 52
    (strip.isHidden, yoursSwitch.isHidden) = (stripWidth == 0, stripWidth == 0)
    strip.frame = CGRect(x: 0, y: 0, width: Measure.strip, height: max(bounds.height - foot, 1))
    yoursSwitch.frame = CGRect(x: 0, y: bounds.height - foot, width: Measure.strip, height: foot)
    // While it is still seen going it stays where it was.
    if isOpen { yours.frame = CGRect(x: stripWidth, y: 0, width: SavedColumn.width, height: bounds.height) }
    flights.frame = beside
    grid.frame = bounds
    placeParts()
    showYours(isOpen)
    // Everything has its place already. Only what one sees of the paper still comes from where it was, unless the pages
    // have another size now, or the window has.
    if laidOut?.isOpen == !isOpen, laidOut?.size == bounds.size, seen.zoom == desk.currentLayout.zoom {
      for part in [desk.scrollView, flights, tray, messages] as [NSView] {
        part.layer.map { Glide.slide($0, from: seen.middle - left - desk.place.paperMiddle) }
      }
    }
    laidOut = (isOpen, bounds.size)
  }

  /// How it was when everything was laid out last.
  private var laidOut: (isOpen: Bool, size: CGSize)?

  /// The column comes and goes softly. What it takes or gives back is there at once.
  private func showYours(_ isOpen: Bool) {
    guard laidOut?.isOpen != isOpen else { return }
    yours.takesAll = isOpen
    guard laidOut != nil else {
      yours.isHidden = !isOpen
      return
    }
    let start: Float? = yours.isHidden ? 0 : nil
    yours.isHidden = false
    guard let layer = yours.layer else { return }
    Glide.fade(layer, of: yours, from: start, to: isOpen ? 1 : 0, seconds: (isOpen ? Motion.hover : .press).seconds) {
      [weak self] in
      // It may have been opened again meanwhile.
      if let self, !self.model.yoursIsOpen { self.yours.isHidden = true }
    }
  }

  /// Where the desk begins, right of the pages and of what was saved.
  private(set) var left = Measure.strip
  /// From here on there is room for the column, the pages, a comfortable page and the margin beside each other.
  private static let roomForYours: CGFloat = Measure.strip + SavedColumn.width + 560 + Measure.margin + 24

  /// Lays everything out again when the column opens or closes.
  private func followYours() {
    withObservationTracking {
      _ = model.yoursIsOpen
    } onChange: { [weak self] in
      Task { @MainActor in
        self?.needsLayout = true
        self?.followYours()
      }
    }
  }

  /// Puts the margin, the tray and messages where the paper is now.
  func placeParts() {
    let place = desk.place
    let height = bounds.height
    func put(_ view: NSView, _ frame: CGRect) { if view.frame != frame { view.frame = frame } }
    put(
      margin,
      CGRect(
        x: place.marginLeft - Measure.arrowReach, y: 0,
        // Its other edge casts a shadow on the desk.
        width: Measure.arrowReach + Measure.margin + 34, height: height))
    let middle = left + place.paperMiddle
    let room = Self.trayRoom
    put(
      tray,
      CGRect(
        x: middle - room.width / 2, y: height - room.height, width: room.width, height: room.height)
    )
    put(messages, CGRect(x: middle - 300, y: 0, width: 600, height: 170))
  }

  // MARK: The keyboard

  /// Whether the keyboard is in the small pages at the left.
  var isInStrip: Bool { (window?.firstResponder as? NSView).map(isStrip) == true }

  func isStrip(_ view: NSView) -> Bool { view.isDescendant(of: strip) }

  /// The same for all pages at a glance.
  var isInGrid: Bool { (window?.firstResponder as? NSView).map(isGrid) == true }
  func isGrid(_ view: NSView) -> Bool { view.isDescendant(of: grid) }
  /// What takes the keys in it, which is one of SwiftUI's own views.
  /// Over them a wheel doesn't scroll the paper that nobody sees.
  func gridIsOver(_ isOver: Bool) { messages.scrollsThrough = isOver ? nil : desk.scrollView }
  var gridKeys: NSView { grid.keyPlaces.first ?? grid }
  /// Among small pages, wherever they lie, Delete and Select All are about pages.
  var isAmongPages: Bool { isInStrip || isInGrid }
  func goToStrip() { window?.makeFirstResponder(strip.keyPlaces.first ?? strip) }

  /// The parts of the window in the order Tab goes through them.
  private var parts: [(view: NSView, isStop: Bool)] {
    let bar = bar.map { [($0 as NSView, $0.isStop)] } ?? []
    // Nothing that lies under all pages has a use for the keys then.
    if model.gridIsOpen { return [(grid, true), (messages, messages.isStop)] + bar }
    return [
      (desk.view, true), (strip, strip.isStop && !strip.isHidden), (yours, yours.isStop && model.yoursIsOpen),
      (margin, margin.isStop), (tray, tray.isStop),
      (messages, messages.isStop),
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

  /// All pages at a glance lie over everything else, so nothing else is found then.
  override func accessibilityChildren() -> [Any]? {
    model.gridIsOpen ? [grid, messages] : super.accessibilityChildren()
  }

  // MARK: Carrying pages out of the window

  /// Whether the pointer is over something else than this window: Finder, the Dock, or the desktop.
  /// Before that the pages stay in the hand, and can come back to the strip.
  func hasLeft(at point: NSPoint) -> Bool {
    window.map { carrier.windowUnder(point) != $0.windowNumber } ?? false
  }

  /// Hands pages to the Mac's own dragging, so that Finder and other apps can take them.
  ///
  /// - Parameter place: Where the pointer is, from the top left of the strip.
  func carryOut(_ ids: [Page.ID], to place: CGPoint) -> Bool {
    guard let window, hasLeft(at: window.convertPoint(toScreen: strip.convert(place, to: nil)))
    else { return false }
    if let onHandOver = carrier.onHandOver {
      onHandOver(ids)
      return true
    }
    guard let event = NSApp.currentEvent, event.type == .leftMouseDragged else { return false }
    // Whatever was wrong with the last copy, this is another one.
    model.unsay(DocumentModel.noCopy)
    let pages = ids.compactMap { model.page($0) }
    guard !pages.isEmpty else { return false }
    let items = pages.map { page -> NSDraggingItem in
      let number = (model.packet.index(of: page.id) ?? 0) + 1
      let promise = PagePromise.provider(
        for: page, number: number, named: Words.current.look.part(model.name, [number])
      ) { [weak model] error in model?.saysNoCopy(error) }
      let item = NSDraggingItem(pasteboardWriter: promise)
      let size = CGSize(
        width: Measure.thumb, height: Measure.thumb * page.size.height / page.size.width)
      let place = convert(event.locationInWindow, from: nil)
      item.setDraggingFrame(
        CGRect(
          x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width,
          height: size.height),
        contents: desk.pictures.sheet(of: page).map { NSImage(cgImage: $0, size: size) })
      return item
    }
    let session = beginDraggingSession(with: items, event: event, source: self)
    session.animatesToStartingPositionsOnCancelOrFail = true
    return true
  }
}

extension NSView {
  /// Everything in this view that the keyboard can go to, in order.
  fileprivate var keyPlaces: [NSView] {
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
  var onHandOver: (([Page.ID]) -> Void)?
}

extension DocumentModel {
  func point(to target: NoteTarget?) {
    guard pointedNote != target else { return }
    pointedNote = target
    desk?.handChanged()
  }
}
