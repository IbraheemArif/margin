import AppKit

/// Takes everything people type, and draws none of it.
///
/// It is the Mac's own text view, so input methods, dead keys, dictation, services, the keys of the
/// text system and VoiceOver all work as they do everywhere. But the letters on the page are drawn
/// by the code that also draws them into the copy. So what is typed never moves when typing ends,
/// and a letter in a row of small squares can stand in its square.
final class TypingView: NSTextView {
  weak var controller: TypingController?
  /// Whether letters go here, as long as the window has the keyboard.
  private(set) var hasKeyboard = false

  init(_ controller: TypingController) {
    self.controller = controller
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer(
      size: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.widthTracksTextView = true
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    super.init(frame: .zero, textContainer: container)
    drawsBackground = false
    isRichText = false
    importsGraphics = false
    usesFontPanel = false
    usesRuler = false
    // The document remembers every step, and these would be a second memory beside it.
    allowsUndo = false
    isAutomaticSpellingCorrectionEnabled = false
    isAutomaticTextReplacementEnabled = false
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    // Guesses by macOS would arrive as if they had been typed, and stand on the page.
    inlinePredictionType = .no
    if #available(macOS 15, *) { mathExpressionCompletionType = .no }
    isVerticallyResizable = false
    isHorizontallyResizable = false
    textContainerInset = .zero
    textColor = .clear
    insertionPointColor = .clear
    selectedTextAttributes = [.backgroundColor: NSColor.clear]
    markedTextAttributes = [.foregroundColor: NSColor.clear]
    if #available(macOS 15.1, *) {
      // The panel can be used. Changing words in place would draw over the page.
      writingToolsBehavior = .limited
      allowedWritingToolsResultOptions = .plainText
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  override init(frame: NSRect, textContainer: NSTextContainer?) {
    super.init(frame: frame, textContainer: textContainer)
  }

  // MARK: Drawing nothing

  override func draw(_ dirtyRect: NSRect) {}
  override func drawBackground(in rect: NSRect) {}
  override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {}
  override var focusRingType: NSFocusRingType {
    get { .none }
    set {}
  }

  // MARK: Saying what happens

  override func didChangeText() {
    super.didChangeText()
    controller?.textChanged()
  }

  override func setSelectedRanges(
    _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
  ) {
    super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    controller?.selectionChanged()
  }

  override func setMarkedText(
    _ string: Any, selectedRange: NSRange, replacementRange: NSRange
  ) {
    if !hasMarkedText() { controller?.beginsComposing() }
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    controller?.textChanged()
  }

  /// Only after this is a letter that was put together from several keys really there. On the way
  /// the text view also calls `unmarkText`.
  override func insertText(_ string: Any, replacementRange: NSRange) {
    isInserting = true
    super.insertText(string, replacementRange: replacementRange)
    isInserting = false
    controller?.endsComposing()
  }

  private var isInserting = false

  override func unmarkText() {
    super.unmarkText()
    if !isInserting { controller?.endsComposing() }
  }

  override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
    guard super.shouldChangeText(in: range, replacementString: replacementString) else {
      return false
    }
    guard let replacementString, !hasMarkedText(), let controller else { return true }
    let next = (string as NSString).replacingCharacters(in: range, with: replacementString)
    if controller.hasRoom(for: next) { return true }
    controller.refuse()
    return false
  }

  /// Everything from outside comes this way: pasted, dropped or from a service.
  override func readSelection(
    from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType
  ) -> Bool {
    guard let controller, let text = pasteboard.string(forType: .string) else {
      return super.readSelection(from: pasteboard, type: type)
    }
    insertText(controller.fitting(text), replacementRange: selectedRange())
    return true
  }

  // MARK: Places

  override func characterIndexForInsertion(at point: NSPoint) -> Int {
    controller?.letter(inView: point) ?? super.characterIndexForInsertion(at: point)
  }

  override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    actualRange?.pointee = range
    return controller?.screenRect(of: range)
      ?? super.firstRect(forCharacterRange: range, actualRange: actualRange)
  }

  override func characterIndex(for point: NSPoint) -> Int {
    guard let window, let controller else { return super.characterIndex(for: point) }
    let place = convert(window.convertPoint(fromScreen: point), from: nil)
    return controller.letter(inView: place)
  }

  // MARK: The pointer

  /// Beside the letters lies the paper, however large the frame of the text is.
  override func hitTest(_ point: NSPoint) -> NSView? {
    controller?.holds(point) == true ? super.hitTest(point) : nil
  }

  override func mouseDown(with event: NSEvent) { controller?.press(event) }
  override func mouseDragged(with event: NSEvent) { controller?.drag(event) }
  override func mouseUp(with event: NSEvent) { controller?.letGo(event) }
  // The desk says what the pointer looks like, over the letters as beside them.
  override func mouseMoved(with event: NSEvent) {}
  override func cursorUpdate(with event: NSEvent) {}
  override func resetCursorRects() {}

  override func menu(for event: NSEvent) -> NSMenu? {
    guard controller?.isPressed != true else { return nil }
    let menu = super.menu(for: event) ?? NSMenu()
    controller?.addItems(to: menu)
    return menu
  }

  override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
  // The desk decides what is in view. This view doesn't know where its letters are drawn, and it
  // would scroll to itself as soon as it is put on the page.
  override func scrollRangeToVisible(_ range: NSRange) {}
  override func scrollToVisible(_ rect: NSRect) -> Bool { false }
  override func magnify(with event: NSEvent) { nextResponder?.magnify(with: event) }

  // MARK: Keys that mean something else here

  override func doCommand(by selector: Selector) {
    if controller?.perform(selector) != true { super.doCommand(by: selector) }
  }

  override func cancelOperation(_ sender: Any?) { controller?.perform(#selector(cancelOperation)) }

  // MARK: The keyboard

  override func becomeFirstResponder() -> Bool {
    hasKeyboard = super.becomeFirstResponder()
    controller?.showCaret()
    return hasKeyboard
  }

  override func resignFirstResponder() -> Bool {
    let resigns = super.resignFirstResponder()
    if resigns {
      hasKeyboard = false
      controller?.lostKeyboard()
    }
    return resigns
  }

  /// In another window the keys go somewhere else, and the caret says so.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    let center = NotificationCenter.default
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      center.removeObserver(self, name: name, object: nil)
      if let window {
        center.addObserver(self, selector: #selector(keyWindowChanged), name: name, object: window)
      }
    }
  }

  @objc private func keyWindowChanged() { controller?.showCaret() }
}
