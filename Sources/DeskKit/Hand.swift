import AppKit
import MarginApp
import MarginCore
import MarginUI

/// Works a real window the way a person would: with a pointer, a keyboard and a trackpad.
///
/// The window gets real events. It can't be seen, lies behind all others with one point of it on the
/// screen, and never takes a click or a key from whoever works at this Mac meanwhile. Nothing is called that a
/// person couldn't reach.
@MainActor
public final class Hand {
  /// A window in which the paper has 848 points of height, whatever stands over it.
  public static let usualSize = CGSize(width: 1440, height: 1002)
  public let controller: DocumentWindowController
  public var window: NSWindow { over ?? unsafeWindow }
  /// Another window of the app that the hand has gone to, such as the settings.
  package var over: NSWindow?
  /// Takes the keys that the menu bar has, instead of the one that the hand makes for itself.
  package var onMenuKey: ((NSEvent) -> Bool)?
  /// What was copied, apart from what the person at this Mac has copied.
  public let clipboard = NSPasteboard.withUniqueName()
  /// What would have been read aloud.
  public let voice = QuietVoice()
  /// What would have gone to the print panel.
  public private(set) var printed: [CheckedCopy] = []
  /// What the job in the list of the printer is called, for each of them.
  public private(set) var printedNames: [String] = []
  /// The lists of ways to send a copy that would have opened, and where the button was for each.
  package private(set) var shared: [(picker: SharePicker, button: CGRect)] = []
  private let unsafeWindow: NSWindow
  var time = ProcessInfo.processInfo.systemUptime
  /// When it clicked last.
  private(set) var clicked: TimeInterval = 0

  public convenience init(_ windows: Windows, size: CGSize = Hand.usualSize) {
    self.init(windows.make(), size: size)
  }

  /// Takes over a window that the app has made by itself and not shown yet.
  ///
  /// - Parameter keepsSettings: Whoever makes the hand has given the app settings of its own already.
  public init(_ controller: DocumentWindowController, size: CGSize = Hand.usualSize, keepsSettings: Bool = false) {
    self.controller = controller
    if !keepsSettings { Self.forgetSettings() }
    unsafeWindow = controller.window ?? NSWindow()
    Self.putOutOfSight(window, size: size)
    window.orderBack(nil)
    controller.clipboard = clipboard
    controller.voice = voice
    controller.onPrint = { [weak self] in
      self?.printed.append($0)
      self?.printedNames.append($1.text)
    }
    controller.onShare = { [weak self] picker, button in
      guard let self else { return }
      let place = button.convert(button.bounds, to: nil)
      shared.append(
        (
          picker,
          CGRect(
            x: place.minX, y: window.frame.height - place.maxY, width: place.width,
            height: place.height)
        ))
    }
    settle()
  }

  private static func forgetSettings() {
    // What a test opens or closes isn't remembered by anything else.
    Settled.store = SettingsInMemory(suiteName: nil) ?? Settled.store
    // Whoever opens a file here again has come to go on. What is asked of everybody else has tests of its own.
    Settled.asksAboutWork = false
    // Nor does anything look into their Documents.
    FinishedPDFs.documents = .temporaryDirectory.appending(path: "hand-documents", directoryHint: .isDirectory)
  }

  /// Makes sure that nobody ever sees a window, also one that the app makes and shows by itself.
  package static func putOutOfSight(_ window: NSWindow, size: CGSize) {
    NSApplication.shared.setActivationPolicy(.prohibited)
    (window as? DocumentWindow)?.isWorkedUnseen = true
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.setContentSize(size)
    // macOS scrolls only what is on a screen, so it stays where the app has put it, and only nobody sees it.
  }

  public convenience init(
    engines: Engines = .standIns(), size: CGSize = Hand.usualSize
  ) {
    let person = Person(engines.keeper)
    self.init(Windows(engines: engines, person: person), size: size)
    Task { await person.load() }
    settle()
  }

  public func close() {
    window.close()
    settle()
    clipboard.releaseGlobally()
  }

  public var model: DocumentModel {
    guard let model = controller.model else { fatalError("No document is open.") }
    return model
  }

  public var desk: DeskController {
    guard let desk = controller.desk else { fatalError("No document is open.") }
    return desk
  }

  /// Where the paper begins, under the title bar and the toolbar.
  public var underBar: CGFloat {
    guard let frame = desk.scrollView.superview.map({ $0.convert($0.bounds, to: nil) }) else { return 0 }
    return window.frame.height - frame.maxY
  }

  // MARK: Waiting

  /// Lets the app do what it has to, as it does between two events.
  public func settle(_ seconds: Double = 0.06) {
    window.contentView?.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
  }

  @discardableResult
  public func wait(_ most: Double = 10, until isDone: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(most)
    while !isDone() {
      guard Date() < end else { return false }
      settle(0.01)
    }
    return true
  }

  public func waitUntilSharp() {
    settle(0.02)
    wait { desk.isSharp && !desk.isMoving }
    settle(0.15)
  }

  /// Opens a document and waits until it is there.
  @discardableResult
  public func open(_ file: URL) -> Bool {
    controller.open(file)
    guard wait(until: { controller.model != nil }) else { return false }
    settle(0.1)
    waitUntilSharp()
    return true
  }

  // MARK: The pointer

  /// Places are measured from the top left of the window.
  public func mouse(
    _ type: NSEvent.EventType, _ place: CGPoint, clicks: Int = 1,
    flags: NSEvent.ModifierFlags = [], after seconds: Double = 0.008
  ) {
    time += seconds
    let event = NSEvent.mouseEvent(
      with: type, location: CGPoint(x: place.x, y: window.frame.height - place.y),
      modifierFlags: flags, timestamp: time, windowNumber: window.windowNumber, context: nil,
      eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)
    if let event { window.sendEvent(event) }
  }

  /// The part of the window that was told last that the pointer is on it.
  private weak var pointedPart: NSView?

  /// Rests the pointer on something, for what is only shown then. The Mac tells a part of the window that the pointer has
  /// come or gone only where the real one is, so it is told here.
  package func point(at place: CGPoint) {
    mouse(.mouseMoved, place)
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    func area(of view: NSView) -> NSTrackingArea? {
      view.trackingAreas.first { $0.owner === view && $0.options.contains(.mouseMoved) }
    }
    func event(_ type: NSEvent.EventType, _ view: NSView) -> NSEvent? {
      area(of: view).flatMap {
        NSEvent.enterExitEvent(
          with: type, location: point, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, trackingNumber: unsafeBitCast($0, to: Int.self), userData: nil)
      }
    }
    if let pointedPart, let left = event(.mouseExited, pointedPart) { pointedPart.mouseExited(with: left) }
    var view = window.contentView?.superview?.hitTest(point)
    while let next = view, area(of: next) == nil { view = next.superview }
    if let view, let entered = event(.mouseEntered, view) { view.mouseEntered(with: entered) }
    pointedPart = view
    settle(0.25)
  }

  public func click(_ place: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
    for count in 1...clicks {
      mouse(.leftMouseDown, place, clicks: count, flags: flags)
      mouse(.leftMouseUp, place, clicks: count, flags: flags)
    }
    clicked = ProcessInfo.processInfo.systemUptime
    settle()
  }

  /// - Parameter rest: How long the pointer is held still before it is let go.
  /// - Parameters:
  ///   - pace: Seconds between two reports of the pointer, as the events say.
  ///   - wait: How long to wait between them in fact.
  public func drag(
    _ way: [CGPoint], flags: NSEvent.ModifierFlags = [], rest: Double = 0, pace: Double = 0.008,
    wait: Double = 0.001
  ) {
    guard let first = way.first, let last = way.last else { return }
    mouse(.leftMouseDown, first, flags: flags)
    for place in way.dropFirst() {
      mouse(.leftMouseDragged, place, flags: flags, after: pace)
      RunLoop.main.run(until: Date().addingTimeInterval(wait))
    }
    if rest > 0 { settle(rest) }
    mouse(.leftMouseUp, last, flags: flags)
    settle()
  }

  public func drag(
    from start: CGPoint, to end: CGPoint, flags: NSEvent.ModifierFlags = [], rest: Double = 0
  ) {
    drag(
      (0...20).map { step in
        let t = CGFloat(step) / 20
        return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
      }, flags: flags, rest: rest)
  }

  /// Where a place on a page is in the window. Pages count from 0, and places on them from their top
  /// left, as they are read.
  public func onPage(_ page: Int, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
    let place = desk.inWindow(page: page, CGPoint(x: x, y: y))
    return CGPoint(x: place.x, y: window.frame.height - place.y)
  }

  // MARK: The keyboard

  public func type(_ text: String) {
    for letter in text { key(String(letter), code: 0, flags: letter.isUppercase ? .shift : []) }
  }

  /// - Parameter isHeld: One of those that come by themselves while the key stays down.
  public func key(
    _ letters: String, code: UInt16, flags: NSEvent.ModifierFlags = [], isHeld: Bool = false, rest: Double = 0.01
  ) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      time += 0.01
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: flags, timestamp: time,
        windowNumber: window.windowNumber, context: nil, characters: letters,
        charactersIgnoringModifiers: letters, isARepeat: isHeld && type == .keyDown, keyCode: code)
      guard let event else { continue }
      // The window is asked before the menu bar.
      if type == .keyDown, flags.contains(.command),
        window.performKeyEquivalent(with: event) || (onMenuKey ?? choose)(event)
      {
        break
      }
      window.sendEvent(event)
    }
    if rest > 0 { settle(rest) }
  }

  // MARK: The menu bar

  private lazy var menu = MainMenu.make(for: AppDelegate(engines: controller.engines))

  /// Every item of the menu bar, in order.
  public var menuItems: [NSMenuItem] {
    func items(_ menu: NSMenu) -> [NSMenuItem] {
      menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) }
    }
    return items(menu)
  }

  /// Does what macOS does with a key while the window is in front: the first one who knows the
  /// command is asked whether it can be done now, and then does it.
  private func choose(_ event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    // Menus write the key above Return in another way than the keyboard does.
    let typed = event.charactersIgnoringModifiers?.lowercased()
    let letter = typed == "\u{7F}" ? "\u{8}" : typed
    let item = menuItems.first {
      $0.action != nil && !$0.keyEquivalent.isEmpty && $0.keyEquivalent.lowercased() == letter
        && $0.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]) == flags
    }
    return item.map(choose) ?? false
  }

  /// Chooses an item by its name, such as *Turn Right*.
  @discardableResult
  public func choose(_ title: String) -> Bool {
    // Some names say how many pages it would be, which the Mac asks about before it shows a menu.
    for item in menuItems { _ = isEnabled(item) }
    let isDone = menuItems.first { $0.title == title && $0.submenu == nil }.map(choose) ?? false
    settle()
    return isDone
  }

  private func choose(_ item: NSMenuItem) -> Bool {
    guard isEnabled(item), let action = item.action, let target = target(for: item) else {
      return false
    }
    return Application.copies(action, in: target) || target.tryToPerform(action, with: item)
  }

  private func target(for item: NSMenuItem) -> NSResponder? {
    var next = window.firstResponder
    while let responder = next {
      if let action = item.action, responder.responds(to: action) { return responder }
      next = responder === window ? controller : responder.nextResponder
    }
    return nil
  }

  public func isEnabled(_ item: NSMenuItem) -> Bool {
    guard let target = target(for: item) else { return false }
    if let judge = target as? any NSMenuItemValidation { return judge.validateMenuItem(item) }
    if let judge = target as? any NSUserInterfaceValidations {
      return judge.validateUserInterfaceItem(item)
    }
    return true
  }

  public enum Key {
    case tab, backTab, escape, enter, delete, left, right, up, down, pageUp, pageDown, home, end

    package var event: (letters: String, code: UInt16, flags: NSEvent.ModifierFlags) {
      func arrow(_ code: Int) -> String {
        String(UnicodeScalar(UInt32(code)).map(Character.init) ?? " ")
      }
      switch self {
      case .tab: return ("\t", 48, [])
      case .backTab: return ("\u{19}", 48, .shift)
      case .escape: return ("\u{1B}", 53, [])
      case .enter: return ("\r", 36, [])
      case .delete: return ("\u{7F}", 51, [])
      case .left: return (arrow(NSLeftArrowFunctionKey), 123, [.function, .numericPad])
      case .pageUp: return (arrow(NSPageUpFunctionKey), 116, .function)
      case .pageDown: return (arrow(NSPageDownFunctionKey), 121, .function)
      case .home: return (arrow(NSHomeFunctionKey), 115, .function)
      case .end: return (arrow(NSEndFunctionKey), 119, .function)
      case .right: return (arrow(NSRightArrowFunctionKey), 124, [.function, .numericPad])
      case .up: return (arrow(NSUpArrowFunctionKey), 126, [.function, .numericPad])
      case .down: return (arrow(NSDownArrowFunctionKey), 125, [.function, .numericPad])
      }
    }
  }

  public func press(_ key: Key, flags: NSEvent.ModifierFlags = [], isHeld: Bool = false, rest: Double = 0.01) {
    let event = key.event
    self.key(event.letters, code: event.code, flags: event.flags.union(flags), isHeld: isHeld, rest: rest)
  }

  /// The menu that the other button of the mouse would open at a place, whatever lies there. It isn't
  /// shown.
  package func menu(at place: CGPoint) -> NSMenu? {
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let event = NSEvent.mouseEvent(
      with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    let view = window.contentView?.superview?.hitTest(point)
    return event.flatMap { view?.menu(for: $0) }
  }

  public func command(_ letter: String, _ flags: NSEvent.ModifierFlags = []) {
    key(letter, code: 0, flags: flags.union(.command))
    settle()
  }

  // MARK: The trackpad

  /// Two fingers moving over the trackpad, in points. Positive goes down the page.
  public func scroll(
    _ distance: CGFloat, across: CGFloat = 0, flags: NSEvent.ModifierFlags = [],
    at place: CGPoint? = nil
  ) {
    guard
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-distance),
        wheel2: Int32(-across), wheel3: 0)
    else { return }
    event.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
    send(event, at: place)
  }

  /// One step of the wheel of a mouse, or several at once if it is turned quickly. Positive goes down
  /// the page.
  public func wheel(_ steps: Int32, flags: NSEvent.ModifierFlags = [], at place: CGPoint? = nil) {
    guard
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -steps, wheel2: 0,
        wheel3: 0)
    else { return }
    event.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
    send(event, at: place)
  }

  /// Two fingers pushing the page and letting it go, as a trackpad reports it: they touch, they
  /// move, they are lifted, and the page runs on by itself.
  ///
  /// Only the desk is told of all that. A list of the Mac's own would go on following the fingers of the real trackpad
  /// after such a beginning, and an event that didn't come from one ends the process. It is pushed as far with a wheel.
  public func swipe(_ distances: [CGFloat], runningOn: [CGFloat] = [], at place: CGPoint? = nil) {
    let point = place.map { CGPoint(x: $0.x, y: window.frame.height - $0.y) }
    if let hit = point.flatMap({ window.contentView?.superview?.hitTest($0) }),
      let own = controller.desk?.scrollView, hit !== own, hit.enclosingScrollView !== own
    {
      for distance in distances + runningOn {
        scroll(distance, at: place)
        RunLoop.main.run(until: Date().addingTimeInterval(0.004))
      }
      return
    }
    func report(_ distance: CGFloat, phase: Int64, momentum: Int64) {
      scroll(distance, phase: phase, momentum: momentum, at: place)
      RunLoop.main.run(until: Date().addingTimeInterval(0.004))
    }
    report(0, phase: 1, momentum: 0)
    for distance in distances { report(distance, phase: 2, momentum: 0) }
    report(0, phase: 4, momentum: 0)
    for (index, distance) in runningOn.enumerated() {
      report(distance, phase: 0, momentum: index == 0 ? 1 : 2)
    }
    if !runningOn.isEmpty { report(0, phase: 0, momentum: 3) }
  }

  /// One report of fingers that scroll, with the numbers that macOS has for its phases: 1 is that they touch down, 2 that
  /// they move, 4 that they are lifted, 8 that it was called off, and 128 that they only lie there. For what runs on
  /// afterwards it is 1, 2 and 3.
  package func scroll(
    _ distance: CGFloat, phase: Int64, momentum: Int64 = 0, flags: NSEvent.ModifierFlags = [], at place: CGPoint? = nil
  ) {
    guard
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-distance), wheel2: 0, wheel3: 0)
    else { return }
    event.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    send(event, at: place)
  }

  private func send(_ event: CGEvent, at place: CGPoint?) {
    guard let scroll = NSEvent(cgEvent: event) else { return }
    let place = place ?? CGPoint(x: window.frame.width / 2, y: window.frame.height / 2)
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    let hit = window.contentView?.superview?.hitTest(point)
    (hit ?? desk.scrollView).scrollWheel(with: PlacedEvent(scroll, at: point, window))
  }

  /// Two fingers moving apart, or together if `amount` is below 1.
  public func pinch(by amount: CGFloat, at place: CGPoint, steps: Int = 12) {
    let each = pow(amount, 1 / CGFloat(steps)) - 1
    let point = CGPoint(x: place.x, y: window.frame.height - place.y)
    for step in 0...steps + 1 {
      let phase: NSEvent.Phase = step == 0 ? .began : step > steps ? .ended : .changed
      let event = PinchEvent(at: point, window, phase: phase, amount: phase == .changed ? each : 0)
      let hit = window.contentView?.superview?.hitTest(point)
      (hit ?? desk.scrollView).magnify(with: event)
      RunLoop.main.run(until: Date().addingTimeInterval(0.004))
    }
    // The paper goes the last bit of the way with the next pictures of the screen, and is laid out then.
    let end = Date().addingTimeInterval(1)
    while desk.leads, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
  }
}

/// Remembers what it was given to read, and makes no sound.
@MainActor
public final class QuietVoice: Voice {
  package init() {}
  public private(set) var text: String?
  public var isSpeaking: Bool { text != nil }
  package func speak(_ text: String) { self.text = text }
  package func stop() { text = nil }
}

/// A scroll as it came from macOS, but over this window wherever the real pointer is.
private final class PlacedEvent: NSEvent {
  private let real: NSEvent
  private let place: CGPoint
  private let target: NSWindow
  private let number: Int

  @MainActor
  init(_ real: NSEvent, at place: CGPoint, _ window: NSWindow) {
    (self.real, self.place, target, number) = (real, place, window, window.windowNumber)
    super.init()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Events are never read from a file.") }

  override var type: NSEvent.EventType { .scrollWheel }
  override var locationInWindow: NSPoint { place }
  override var window: NSWindow? { target }
  override var windowNumber: Int { number }
  override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
  override var modifierFlags: NSEvent.ModifierFlags { real.modifierFlags }
  override var hasPreciseScrollingDeltas: Bool { real.hasPreciseScrollingDeltas }
  override var scrollingDeltaX: CGFloat { real.scrollingDeltaX }
  override var scrollingDeltaY: CGFloat { real.scrollingDeltaY }
  override var deltaX: CGFloat { real.deltaX }
  override var deltaY: CGFloat { real.deltaY }
  override var phase: NSEvent.Phase { real.phase }
  override var momentumPhase: NSEvent.Phase { real.momentumPhase }
  override var cgEvent: CGEvent? { real.cgEvent }
}

/// Two fingers on a trackpad. macOS has no public way to make one.
private final class PinchEvent: NSEvent {
  private let place: CGPoint
  private let target: NSWindow
  private let part: NSEvent.Phase
  private let amount: CGFloat
  private let number: Int

  @MainActor
  init(at place: CGPoint, _ window: NSWindow, phase: NSEvent.Phase, amount: CGFloat) {
    (self.place, target, part, self.amount) = (place, window, phase, amount)
    number = window.windowNumber
    super.init()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Events are never read from a file.") }

  override var type: NSEvent.EventType { .magnify }
  override var locationInWindow: NSPoint { place }
  override var window: NSWindow? { target }
  override var windowNumber: Int { number }
  override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
  override var modifierFlags: NSEvent.ModifierFlags { [] }
  override var phase: NSEvent.Phase { part }
  override var magnification: CGFloat { amount }
}
