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
  private let tray: OverlayHost<TrayPart>
  private let messages: OverlayHost<MessagePart>
  private let flights: OverlayHost<FlightsView>
  private let carrier = Carrier()
  /// The room a tool's options need above the tray, and its shadow under it.
  private static let trayRoom = CGSize(width: 900, height: 230)

  init(_ model: DocumentModel, _ state: WindowState) {
    self.model = model
    let desk = DeskController(model)
    self.desk = desk
    strip = OverlayHost(StripPart(model: model, pictures: desk.pictures, carrier: carrier))
    margin = OverlayHost(MarginPart(model: model, state: desk.margin, place: desk.place))
    tray = OverlayHost(TrayPart(model: model))
    messages = OverlayHost(MessagePart(model: model, state: state))
    flights = OverlayHost(
      FlightsView(flights: desk.flights, place: desk.place) { [unowned desk] in desk.paperTop })
    super.init(frame: .zero)
    addSubview(desk.scrollView)
    // Between the paper and the scrollers, so that scrolling over the margin scrolls the paper and
    // the scroller is never hidden.
    desk.scrollView.addSubview(
      margin, positioned: .below, relativeTo: desk.scrollView.verticalScroller)
    strip.takesAll = true
    margin.isBesideTyping = true
    tray.isBesideTyping = true
    messages.isBesideTyping = true
    // The tray lies where the pointer often rests, and must not be a hole in the page.
    tray.scrollsThrough = desk.scrollView
    messages.scrollsThrough = desk.scrollView
    for part in [flights, strip, tray, messages] as [NSView] { addSubview(part) }
    carrier.stage = self
    desk.onPlaceChange = { [weak self] in self?.placeParts() }
    desk.covers = { [weak self] in self?.tray.covered ?? [] }
    takeFiles()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    let beside = CGRect(
      x: Measure.strip, y: 0, width: max(bounds.width - Measure.strip, 1), height: bounds.height)
    if desk.scrollView.frame != beside { desk.scrollView.frame = beside }
    strip.frame = CGRect(x: 0, y: 0, width: Measure.strip, height: bounds.height)
    flights.frame = beside
    placeParts()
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
    let middle = Measure.strip + place.paperMiddle
    let room = Self.trayRoom
    put(
      tray,
      CGRect(
        x: middle - room.width / 2, y: height - room.height, width: room.width, height: room.height)
    )
    put(messages, CGRect(x: middle - 300, y: 0, width: 600, height: 170))
  }

  /// Whether the keyboard is in the small pages at the left.
  var isInStrip: Bool {
    (window?.firstResponder as? NSView)?.isDescendant(of: strip) == true
  }

  func begin() {
    layoutSubtreeIfNeeded()
    desk.begin()
    placeParts()
  }

  // MARK: Carrying pages out of the window

  /// Hands pages to the Mac's own dragging, so that Finder and other apps can take them.
  func carryOut(_ ids: [Page.ID]) -> Bool {
    guard let event = NSApp.currentEvent, event.type == .leftMouseDragged, window != nil else {
      return false
    }
    let pages = ids.compactMap { model.page($0) }
    guard !pages.isEmpty else { return false }
    let items = pages.map { page -> NSDraggingItem in
      let number = (model.packet.index(of: page.id) ?? 0) + 1
      let promise = PagePromise.provider(
        for: page, named: "\(model.name), page \(number)"
      ) { [weak model] error in model?.show(error) }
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
}

extension DocumentModel {
  func point(to target: NoteTarget?) {
    guard pointedNote != target else { return }
    pointedNote = target
    desk?.handChanged()
  }
}
