import AppKit

/// Takes everything people type, and draws none of it.
///
/// It is the Mac's own text view, so input methods, dead keys, dictation, services, the keys of the
/// text system and VoiceOver all work as they do everywhere. But the letters on the page are drawn
/// by the code that also draws them into the copy. So what is typed never moves when typing ends,
/// and a letter in a row of small squares can stand in its square.
final class TypingView: NSTextView {
  weak var controller: TypingController?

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
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    controller?.textChanged()
  }

  override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
    guard super.shouldChangeText(in: range, replacementString: replacementString) else {
      return false
    }
    guard let replacementString, !hasMarkedText(), let controller else { return true }
    let next = (string as NSString).replacingCharacters(in: range, with: replacementString)
    if controller.hasRoom(for: next) { return true }
    NSSound.beep()
    return false
  }

  // MARK: Places

  override func characterIndexForInsertion(at point: NSPoint) -> Int {
    controller?.index(at: point) ?? super.characterIndexForInsertion(at: point)
  }

  override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    actualRange?.pointee = range
    return controller?.screenRect(of: range)
      ?? super.firstRect(forCharacterRange: range, actualRange: actualRange)
  }

  override func characterIndex(for point: NSPoint) -> Int {
    guard let window, let controller else { return super.characterIndex(for: point) }
    return controller.index(at: convert(window.convertPoint(fromScreen: point), from: nil))
  }

  // MARK: The pointer

  override func mouseDown(with event: NSEvent) {
    let place = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    let start = event.modifierFlags.contains(.shift) ? selectedRange().location : place
    let unit: NSSelectionGranularity =
      switch event.clickCount {
      case 1: .selectByCharacter
      case 2: .selectByWord
      default: .selectByParagraph
      }
    select(from: start, to: place, unit)
    dragStart = (start, unit)
  }

  private var dragStart: (index: Int, unit: NSSelectionGranularity)?

  override func mouseDragged(with event: NSEvent) {
    guard let dragStart else { return }
    let place = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    select(from: dragStart.index, to: place, dragStart.unit)
    autoscroll(with: event)
  }

  override func mouseUp(with event: NSEvent) { dragStart = nil }

  private func select(from start: Int, to end: Int, _ unit: NSSelectionGranularity) {
    let range = NSRange(location: min(start, end), length: abs(end - start))
    setSelectedRange(selectionRange(forProposedRange: range, granularity: unit))
  }

  override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
  // The desk decides what is in view. This view doesn't know where its letters are drawn.
  override func scrollRangeToVisible(_ range: NSRange) {}
  override func magnify(with event: NSEvent) { nextResponder?.magnify(with: event) }

  // MARK: Keys that mean something else here

  override func doCommand(by selector: Selector) {
    if controller?.perform(selector) != true { super.doCommand(by: selector) }
  }

  override func cancelOperation(_ sender: Any?) { controller?.perform(#selector(cancelOperation)) }

  override func resignFirstResponder() -> Bool {
    let resigns = super.resignFirstResponder()
    if resigns { controller?.lostFocus() }
    return resigns
  }
}
