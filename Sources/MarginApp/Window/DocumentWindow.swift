import AppKit
import MarginUI

/// A window of the app. It knows that Undo means the document, unless someone types in a field.
public final class DocumentWindow: NSWindow {
  var controller: DocumentWindowController? { windowController as? DocumentWindowController }

  init(size: CGSize) {
    super.init(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    // An empty toolbar makes macOS put the window's buttons in the middle of our bar.
    let toolbar = NSToolbar(identifier: "bar")
    toolbar.showsBaselineSeparator = false
    // Without room for names it is exactly as high as our bar.
    toolbar.displayMode = .iconOnly
    toolbar.autosavesConfiguration = false
    self.toolbar = toolbar
    toolbarStyle = .unified
    titlebarSeparatorStyle = .none
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = Palette.desk.nsColor
    minSize = Measure.smallestWindow
    isReleasedWhenClosed = false
    // macOS would keep a picture of the open document for the next launch.
    isRestorable = false
    tabbingMode = .automatic
    tabbingIdentifier = "document"
    collectionBehavior = [.fullScreenPrimary]
    acceptsMouseMovedEvents = true
  }

  /// Tools for developers work a window that is never in front. It behaves as if it were.
  package var isWorkedUnseen = false
  public override var isKeyWindow: Bool { isWorkedUnseen || super.isKeyWindow }
  public override var isMainWindow: Bool { isWorkedUnseen || super.isMainWindow }
  /// macOS would bring it back onto the screen.
  public override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect {
    isWorkedUnseen ? frame : super.constrainFrameRect(frame, to: screen)
  }
  /// A window that could come to the front keeps the first click for doing so.
  public override var canBecomeKey: Bool { !isWorkedUnseen && super.canBecomeKey }

  // MARK: The keyboard

  /// However it gets into the small pages, the keys mean pages there. Nothing on the paper may look as if
  /// Delete were about it.
  public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    // A press on a button among them leaves the keys where they are, and SwiftUI would take them.
    if isPressing, let view = responder as? NSView, let stage = controller?.stage, stage.isStrip(view),
      stage.isStripButton(at: pointer)
    {
      return false
    }
    let isDone = super.makeFirstResponder(responder)
    if controller?.stage?.isAmongPages == true { controller?.model?.letGoOnPaper() }
    controller?.showSteps()
    return isDone
  }

  /// A press is being handed to whatever lies under the pointer.
  private(set) var isPressing = false

  /// Whatever somebody does comes after all that they did before, also if that is still being worked out aside. So each
  /// key, each press and each command begins here with the document as it is then, and nothing further on has to think of
  /// it. They wait for a moment at most, and are the only ones who can notice.
  ///
  /// These are all the ways in: `sendEvent`, `performKeyEquivalent`, and `mayDo`, which the Mac asks before anything in a
  /// menu is done. What only looks at the document, such as scrolling, zooming and moving the pointer, waits for nothing.
  ///
  /// Fingers that lead the size of the pages may still rest on the trackpad. Whatever is done meanwhile is about the desk
  /// as it is seen, so it is laid out like that first.
  private func finishWhatWasAsked() {
    controller?.model?.finishLargeStep()
    controller?.desk?.settleLead()
  }

  public override func sendEvent(_ event: NSEvent) {
    if [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) {
      // Escape puts the pages back while the number in the bar is dragged, so they aren't laid out before that.
      if event.type == .keyDown, event.keyCode == 53, controller?.desk?.sizeDrag != nil {
        controller?.model?.finishLargeStep()
      } else {
        finishWhatWasAsked()
      }
    }
    defer { if [.keyDown, .leftMouseDown, .leftMouseUp].contains(event.type) { controller?.showSteps() } }
    follow(event)
    if onlyHurries(event) || isLeftOver(event) || isForCard(event) { return }
    if controller?.desk?.keepsForLater(event) == true { return }
    if let model = controller?.model, model.isWalking {
      switch event.type {
      case .keyDown:
        model.hurry()
        // These only say that nobody wants to watch. Any other key is meant as what it is as well.
        if event.onlySaysEnough { return }
      case .scrollWheel, .magnify, .smartMagnify:
        // What is left of a movement before isn't meant, nor is a finger that only rests there.
        guard event.momentumPhase.isEmpty, event.type != .scrollWheel || abs(event.scrollingDeltaY) > 3 else { return }
        model.hurry()
      default: break
      }
    }
    if event.type == .leftMouseDown { controller?.pressed(pressedPart) }
    if event.type == .leftMouseDown || event.type == .keyDown && !event.isDelete {
      controller?.model?.letterTakenAt = nil
    }
    if event.type == .keyDown, event.keyCode == 53, controller?.desk?.callOffDrag() == true { return }
    if event.type == .keyDown, event.specialKey == .tab || event.specialKey == .backTab,
      event.modifierFlags.isDisjoint(with: [.command, .control, .option])
    {
      // Whether it goes to buttons may have been changed with a key since. Then they get their places first.
      if KeyboardNavigation.shared.ask() { contentView?.layoutSubtreeIfNeeded() }
      if controller?.stage?.tab(backwards: event.modifierFlags.contains(.shift)) == true { return }
    }
    if isHeldOnTheWay(event) || controller?.desk?.isLostAtLine(event) == true { return }
    // Among the small pages.
    if event.isHeldDelete, controller?.stage?.isAmongPages == true { return }
    isPressing = event.type == .leftMouseDown
    // Somebody who types in a blank on the way ticks a box beside it, and goes on typing.
    let leavesKeys = isPressing && controller?.desk?.leavesKeys(event) == true
    DoublePress.handing(on: event) { super.sendEvent(event) }
    isPressing = false
    if leavesKeys { controller?.desk?.takeKeyboard() }
    // The key that led to the first blank is still down as well.
    if event.goesOnTheWay, controller?.model?.goingThrough != nil { keyOnTheWay = event.keyCode }
  }

  /// The key that somebody goes from blank to blank with, until it is up.
  private var keyOnTheWay: UInt16?

  /// While going through the blanks a key goes on once, however long it is held: nobody may fill in half a form by
  /// leaning on Return. Delete held down takes away the letters, and stops where there are none left.
  private func isHeldOnTheWay(_ event: NSEvent) -> Bool {
    if event.type == .keyUp, event.keyCode == keyOnTheWay { keyOnTheWay = nil }
    guard event.goesOnTheWay else { return false }
    guard event.isARepeat, event.keyCode == keyOnTheWay else {
      keyOnTheWay = controller?.model?.goingThrough == nil ? nil : event.keyCode
      return false
    }
    guard event.isHeldDelete else { return true }
    if controller?.model?.typedText.isEmpty == false { return false }
    // Whoever still holds it is still taking the word back.
    controller?.model?.letterTakenAt = .now
    return true
  }

  /// The window gets the keys itself while nothing in it has the keyboard, as before a document is
  /// open.
  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 53, let controller, controller.state.model == nil,
      controller.state.isOpening || controller.state.shown != nil
    {
      return controller.escapeEmpty()
    }
    super.keyDown(with: event)
  }

  /// While someone types, the keys that delete and that go through a text are for the text, also
  /// with Command. The menus would take them for pages.
  public override func performKeyEquivalent(with event: NSEvent) -> Bool {
    finishWhatWasAsked()
    if event.type == .keyDown, event.modifierFlags.contains(.command) { controller?.model?.forgetEarly() }
    if event.type == .keyDown, event.modifierFlags.contains(.command), let state = controller?.state, state.card != nil
    {
      // The menus have the same keys as the card, and they are meant as they stand there.
      state.card = nil
      return super.performKeyEquivalent(with: event)
    }
    if event.type == .keyDown, event.modifierFlags.contains(.command), let model = controller?.model, model.isWalking {
      // Whoever closes the window, quits or asks for a copy means that, and what is being put on the pages belongs to it.
      model.hurry()
    }
    // A copy that is made now has what is being drawn or covered. Only Command-Z takes it back instead.
    if event.type == .keyDown, event.modifierFlags.contains(.command),
      event.modifierFlags.contains(.shift) || event.charactersIgnoringModifiers?.lowercased() != "z"
    {
      controller?.desk?.finishGesture()
    }
    let keys: [NSEvent.SpecialKey] = [
      .delete, .backspace, .deleteForward, .upArrow, .downArrow, .leftArrow, .rightArrow,
    ]
    if event.type == .keyDown, event.modifierFlags.contains(.command),
      let text = firstResponder as? NSTextView, let key = event.specialKey, keys.contains(key)
    {
      text.keyDown(with: event)
      return true
    }
    if event.isHeldDelete, event.modifierFlags.contains(.command) { return true }
    return super.performKeyEquivalent(with: event)
  }

  /// Keys that went to a card. It may be gone before they are up again, and then nothing else hears of that.
  private var cardKeys: Set<UInt16> = []

  private func isForCard(_ event: NSEvent) -> Bool {
    switch event.type {
    case .keyDown:
      guard let controller, controller.state.card != nil else {
        cardKeys.remove(event.keyCode)
        return false
      }
      cardKeys.insert(event.keyCode)
      controller.takeCardKey(event)
      return true
    case .keyUp: return cardKeys.remove(event.keyCode) != nil
    default: return false
    }
  }

  // MARK: The pointer

  /// Whether the person works with the keys just now, and not with the pointer.
  private(set) var isKeyed = false
  private var pointerSeen = CGPoint(x: -1, y: -1)

  private func follow(_ event: NSEvent) {
    switch event.type {
    case .keyDown, .keyUp: isKeyed = true
    case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .mouseMoved:
      (isKeyed, pointerSeen) = (false, event.locationInWindow)
    default: break
    }
  }

  /// Where the pointer is. In a window that is worked unseen it is where it was said to be, and not where the real one
  /// is.
  var pointer: CGPoint { isWorkedUnseen ? pointerSeen : mouseLocationOutsideOfEventStream }

  /// Says where the pointer is to somebody who hasn't heard of it for a while.
  var restingPointer: NSEvent? {
    NSEvent.mouseEvent(
      with: .mouseMoved, location: pointer, modifierFlags: isWorkedUnseen ? [] : NSEvent.modifierFlags,
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil, eventNumber: 0,
      clickCount: 0, pressure: 0)
  }

  // MARK: Presses that only say that nobody wants to watch

  /// Buttons that were pressed for that, until they are up again.
  private var hurrying: Set<Int> = []

  /// While things are put on the pages one after another, or the view still flies back from there, everything moves
  /// under the pointer. So a press means only that it should be over, and not whatever it happened to hit. What stands
  /// still over the pages, such as the toolbar, is pressed as always, once it is over.
  private func onlyHurries(_ event: NSEvent) -> Bool {
    switch event.type {
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
      guard let model = controller?.model, model.isWalking || controller?.desk?.closeUp != nil else {
        hurrying.remove(event.buttonNumber)
        return false
      }
      if let stage = controller?.stage, !stage.convert(stage.bounds, to: nil).contains(event.locationInWindow) {
        hurrying.remove(event.buttonNumber)
        model.hurry()
        return false
      }
      hurrying.insert(event.buttonNumber)
      // The second press of a double click belongs to this one, and does nothing either.
      pressedPart = nil
      model.hurry()
      return true
    case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: return hurrying.contains(event.buttonNumber)
    case .leftMouseUp, .rightMouseUp, .otherMouseUp: return hurrying.remove(event.buttonNumber) != nil
    default: return false
    }
  }

  // MARK: Double clicks

  /// What the first press of a row was on.
  private weak var pressedPart: NSView?
  private var pressedAt: TimeInterval = 0
  /// Nothing hears of this press until the button is up again.
  private var isIgnored = false

  /// The second press of a double click is about what the first one was on. macOS hands it to the same
  /// view again, also if that lies under a sheet by now, or to whatever is there if the view is gone.
  /// Neither was meant.
  private func isLeftOver(_ event: NSEvent) -> Bool {
    switch event.type {
    case .leftMouseDown:
      let part = part(at: event.locationInWindow)
      // The first press may have been on something else than this window.
      let follows = event.timestamp - pressedAt < 2 * NSEvent.doubleClickInterval
      isIgnored = event.clickCount > 1 && !(follows && part === pressedPart)
      pressedAt = event.timestamp
      if !isIgnored { pressedPart = part }
      return isIgnored
    case .leftMouseDragged: return isIgnored
    case .leftMouseUp:
      defer { isIgnored = false }
      return isIgnored
    default: return false
    }
  }

  private func part(at point: NSPoint) -> NSView? {
    let hit = contentView?.superview?.hitTest(point)
    var view = hit
    while let next = view, !(next is any WindowPart) { view = next.superview }
    return view ?? hit
  }

  // MARK: Undo

  private var field: NSTextView? {
    guard let text = firstResponder as? NSTextView, text.isFieldEditor else { return nil }
    return text
  }

  @objc func undo(_ sender: Any?) {
    if let field { return step(in: field) { $0.undo() } }
    // What is being done just now is the last thing, and all of it is taken back.
    if controller?.desk?.callOffDrag() != true { controller?.model?.undo() }
  }

  @objc func redo(_ sender: Any?) {
    if let field { step(in: field) { $0.redo() } } else { controller?.model?.redo() }
  }

  /// The field has to hear of it, or what is looked for would be another word than the one that stands there.
  private func step(in field: NSTextView, _ step: (UndoManager) -> Void) {
    guard let manager = field.undoManager else { return }
    step(manager)
    field.didChangeText()
  }

  public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
    mayDo { canStep(item) ?? super.validateMenuItem(item) }
  }

  /// Something in a menu is about to be chosen, in the menu bar or by its key.
  func mayDo(_ answer: () -> Bool) -> Bool {
    finishWhatWasAsked()
    return answer()
  }

  /// Whether Undo or Redo can do something, and what: also for the bar, which only shows it. Nil for anything else.
  func canStep(_ item: NSMenuItem) -> Bool? {
    switch item.action {
    case #selector(undo(_:)):
      let packet = controller?.model?.packet
      item.title = (field == nil ? packet?.undoName : nil).map { "Undo \($0)" } ?? "Undo"
      // What is still being worked out can be taken back like anything else.
      let hasStep = packet?.canUndo == true || controller?.model?.largeStep != nil || controller?.desk?.isHeld == true
      return field?.undoManager?.canUndo ?? (canChange && hasStep)
    case #selector(redo(_:)):
      let packet = controller?.model?.packet
      item.title = (field == nil ? packet?.redoName : nil).map { "Redo \($0)" } ?? "Redo"
      return field?.undoManager?.canRedo ?? (canChange && packet?.canRedo == true)
    default: return nil
    }
  }

  /// While one of our sheets is open, the document under it stays as it is.
  private var canChange: Bool { controller?.model?.sheet == nil }
}

extension NSEvent {
  /// Return, Space, Escape and Delete while things are put on the pages one after another.
  fileprivate var onlySaysEnough: Bool {
    let keys: [SpecialKey] = [.carriageReturn, .enter, .newline, .delete, .backspace, .deleteForward]
    return keyCode == 53 || charactersIgnoringModifiers == " " || specialKey.map(keys.contains) == true
  }

  /// Return, Tab and Delete, which go from one blank to the next. With Option, Return begins a line.
  fileprivate var goesOnTheWay: Bool {
    let keys: [SpecialKey] = [
      .carriageReturn, .enter, .newline, .tab, .backTab, .delete, .backspace, .deleteForward,
    ]
    return type == .keyDown && modifierFlags.isDisjoint(with: [.command, .control, .option])
      && specialKey.map(keys.contains) == true
  }

  /// Delete held down goes on deleting letters. Pages it takes out one for each press, or a moment too
  /// long would empty a document.
  fileprivate var isHeldDelete: Bool { isDelete && isARepeat }

  fileprivate var isDelete: Bool {
    type == .keyDown && [.delete, .backspace, .deleteForward].contains(specialKey)
  }
}

/// Something in the window that a person sees as one thing: the paper, the margin, the toolbar, a sheet.
protocol WindowPart: NSView {}

/// Where the window can be taken hold of: the bar and the toolbar, beside what can be pressed in them.
final class BarHandle: NSView, WindowPart {
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
      case "Minimize": window?.performMiniaturize(nil)
      case "None": break
      default: window?.performZoom(nil)
      }
    } else if event.clickCount == 1 {
      window?.performDrag(with: event)
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
