import AppKit
import SwiftUI

/// A line to type in, in which the number of the page is a small pill and not a code. The words outside of it have `{n}`
/// and `{total}` as they always had, and nobody has to know.
struct PillField: View {
  let name: String
  @Binding var text: String
  let writer: PillWriter
  let onSubmit: () -> Void
  let onCancel: () -> Void
  @Themed private var theme
  @State private var isFocused = false

  var body: some View {
    PillText(
      name: name, text: $text, isFocused: $isFocused, writer: writer, scale: theme.textScale, onSubmit: onSubmit,
      onCancel: onCancel
    )
    .padding(.horizontal, 8)
    .frame(height: theme.grown(28))
    .background { MarginFieldGround(isFocused: isFocused) }
  }
}

/// What stands for a number.
enum Pill: String, CaseIterable {
  case number = "{n}"
  case last = "{total}"

  var name: String {
    let words = Words.current.labels
    return self == .number ? words.number : words.lastNumber
  }
}

/// Puts a pill where the caret is, for the buttons under the field.
@MainActor
final class PillWriter {
  fileprivate weak var view: PillTextView?

  func add(_ pill: Pill) {
    guard let view else { return }
    // A press on a button may have taken the keyboard, and what was selected is still known.
    view.window?.makeFirstResponder(view)
    view.insertText(view.pill(pill), replacementRange: view.selectedRange())
  }

  func focus() {
    guard let view else { return }
    view.window?.makeFirstResponder(view)
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
  }
}

private struct PillText: NSViewRepresentable {
  let name: String
  @Binding var text: String
  @Binding var isFocused: Bool
  let writer: PillWriter
  let scale: CGFloat
  let onSubmit: () -> Void
  let onCancel: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSScrollView {
    let view = PillTextView()
    view.delegate = context.coordinator
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    (scroll.hasVerticalScroller, scroll.hasHorizontalScroller) = (false, false)
    (scroll.verticalScrollElasticity, scroll.horizontalScrollElasticity) = (.none, .none)
    scroll.documentView = view
    writer.view = view
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? PillTextView else { return }
    context.coordinator.field = self
    writer.view = view
    view.setAccessibilityLabel(name)
    view.onFocus = { isHere in DispatchQueue.main.async { if isFocused != isHere { isFocused = isHere } } }
    let isOtherSize = view.textScale != scale
    view.textScale = scale
    if isOtherSize || view.written != text { view.show(text) }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
    let height = (nsView.documentView as? PillTextView)?.lineHeight ?? 17
    return CGSize(width: proposal.width ?? 120, height: height)
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var field: PillText?

    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? PillTextView, !view.hasMarkedText() else { return }
      // Somebody who still types the code means what it stands for.
      if Pill.allCases.contains(where: { view.string.contains($0.rawValue) }) { view.show(view.written) }
      if field?.text != view.written { field?.text = view.written }
    }

    func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
      switch selector {
      case #selector(NSResponder.insertNewline), #selector(NSResponder.insertLineBreak),
        #selector(NSResponder.insertNewlineIgnoringFieldEditor):
        field?.onSubmit()
      case #selector(NSResponder.cancelOperation): field?.onCancel()
      case #selector(NSResponder.insertTab): view.window?.selectNextKeyView(nil)
      case #selector(NSResponder.insertBacktab): view.window?.selectPreviousKeyView(nil)
      default: return false
      }
      return true
    }
  }
}

/// One line of text with pills in it.
final class PillTextView: NSTextView {
  var textScale: CGFloat = 1
  var onFocus: (Bool) -> Void = { _ in }

  init() {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let endless = CGFloat.greatestFiniteMagnitude
    let container = NSTextContainer(size: CGSize(width: endless, height: endless))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    super.init(frame: CGRect(x: 0, y: 0, width: 10, height: 17), textContainer: container)
    drawsBackground = false
    isRichText = false
    importsGraphics = false
    allowsUndo = true
    isHorizontallyResizable = true
    maxSize = CGSize(width: endless, height: endless)
    textContainerInset = .zero
    insertionPointColor = Palette.find.nsColor
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticSpellingCorrectionEnabled = false
    isAutomaticTextReplacementEnabled = false
    inlinePredictionType = .no
    setAccessibilityRole(.textField)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  override init(frame: NSRect, textContainer: NSTextContainer?) {
    super.init(frame: frame, textContainer: textContainer)
  }

  private var letters: NSFont {
    SystemFont.nsFont(size: ControlType.body.size * textScale, weight: ControlType.body.weight)
  }
  private var attributes: [NSAttributedString.Key: Any] {
    [.font: letters, .foregroundColor: Palette.ink.nsColor]
  }
  var lineHeight: CGFloat { ceil(letters.ascender - letters.descender + letters.leading) }

  // MARK: Words and pills

  /// What it says, with the codes that the file has.
  var written: String { Self.written(attributedString()) }

  private static func written(_ text: NSAttributedString) -> String {
    var written = ""
    text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { found, range, _ in
      if let found = found as? PillAttachment {
        written += String(repeating: found.pill.rawValue, count: range.length)
      } else {
        written += (text.string as NSString).substring(with: range)
      }
    }
    return written
  }

  /// What it says, for whoever hears it.
  private var said: String {
    Pill.allCases.reduce(written) { $0.replacingOccurrences(of: $1.rawValue, with: $1.name) }
  }

  func pill(_ pill: Pill) -> NSAttributedString {
    let made = NSMutableAttributedString(attachment: PillAttachment(pill, letters, textScale))
    made.addAttributes(attributes, range: NSRange(location: 0, length: made.length))
    return made
  }

  private func dressed(_ text: String) -> NSAttributedString {
    let all = NSMutableAttributedString()
    var rest = text[...]
    while !rest.isEmpty {
      let next = Pill.allCases.compactMap { pill in rest.range(of: pill.rawValue).map { (pill, $0) } }
        .min { $0.1.lowerBound < $1.1.lowerBound }
      let words = rest[..<(next?.1.lowerBound ?? rest.endIndex)]
      all.append(NSAttributedString(string: String(words), attributes: attributes))
      guard let (pill, place) = next else { break }
      all.append(self.pill(pill))
      rest = rest[place.upperBound...]
    }
    return all
  }

  /// Shows other words, with the caret as far from the end as it was.
  func show(_ text: String) {
    let fromEnd = max(string.utf16.count - selectedRange().upperBound, 0)
    textStorage?.setAttributedString(dressed(text))
    typingAttributes = attributes
    setSelectedRange(NSRange(location: max(string.utf16.count - fromEnd, 0), length: 0))
  }

  override func insertText(_ inserted: Any, replacementRange: NSRange) {
    super.insertText(inserted, replacementRange: replacementRange)
    // After a pill the letters would take on what it is made of.
    typingAttributes = attributes
  }

  // MARK: The clipboard

  /// Whoever pastes it here again gets the pills, and elsewhere there is no empty box.
  override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
    guard type == .string else { return super.writeSelection(to: pasteboard, type: type) }
    return pasteboard.setString(
      Self.written(attributedString().attributedSubstring(from: selectedRange())), forType: type)
  }

  override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
    guard let text = pasteboard.string(forType: .string) else { return false }
    let line = text.components(separatedBy: .newlines).joined(separator: " ")
    insertText(dressed(line), replacementRange: selectedRange())
    return true
  }

  // MARK: The keyboard and VoiceOver

  override func becomeFirstResponder() -> Bool {
    let isHere = super.becomeFirstResponder()
    if isHere { onFocus(true) }
    return isHere
  }

  override func resignFirstResponder() -> Bool {
    let goes = super.resignFirstResponder()
    if goes { onFocus(false) }
    return goes
  }

  override func accessibilityValue() -> String? { said }
}

/// The picture of a pill.
private final class PillAttachment: NSTextAttachment {
  let pill: Pill

  init(_ pill: Pill, _ letters: NSFont, _ scale: CGFloat) {
    self.pill = pill
    super.init(data: nil, ofType: nil)
    let font = SystemFont.nsFont(size: 11.5 * scale, weight: ControlType.button.weight)
    let words: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Palette.deep.nsColor]
    let name = pill.name as NSString
    let text = name.size(withAttributes: words)
    let height = (18 * scale).rounded()
    // A little room at both sides, so that two of them and the caret don't touch.
    let size = CGSize(width: ceil(text.width) + 14 + 2, height: height)
    image = NSImage(size: size, flipped: false) { area in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      let shape = RoundedRectangle.rounded(Corner.small).path(in: area.insetBy(dx: 1, dy: 0)).cgPath
      context.addPath(shape)
      context.setFillColor(Palette.find.opacity(0.16).cgColor)
      context.fillPath()
      name.draw(at: CGPoint(x: 8, y: ((height - text.height) / 2).rounded()), withAttributes: words)
      return true
    }
    let middle = (letters.capHeight - height) / 2
    bounds = CGRect(x: 0, y: middle.rounded(), width: size.width, height: height)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Pills are never read from a file.") }
}
