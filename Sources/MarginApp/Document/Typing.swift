import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Cuts what is done into steps that Undo takes back one by one: a few words, and not letters or
/// pages.
struct TypingPace {
  /// The gesture of the step that is under way, or was last.
  private(set) var gesture: Packet.Gesture?
  private var goesOn = false
  private var last: Date = .distantPast
  private var wasDeleting = false
  private static let pause: TimeInterval = 1.2

  /// The gesture for going from one text to the next.
  mutating func gesture(from old: String, to new: String, now: Date = .now) -> Packet.Gesture {
    let isDeleting = new.utf16.count < old.utf16.count
    let beginsWord = old.last?.isWhitespace == true && new.last?.isWhitespace == false
    let isPaste = new.utf16.count > old.utf16.count + 1
    if beginsWord || isPaste || isDeleting != wasDeleting { rest() }
    wasDeleting = isDeleting
    return next(now)
  }

  /// The same as the last one, unless there was a pause or something else came between.
  mutating func next(_ now: Date = .now) -> Packet.Gesture {
    defer { (goesOn, last) = (true, now) }
    if goesOn, let gesture, now.timeIntervalSince(last) < Self.pause { return gesture }
    let next = Packet.Gesture()
    gesture = next
    return next
  }

  /// What comes next is a new step.
  mutating func rest() { goesOn = false }
}

// Text typed on the page itself.

extension DocumentModel {
  /// What the text being typed says now.
  public var typedText: String {
    guard let typing else { return "" }
    switch typing.target {
    case .text: return typedNote?.text ?? ""
    case .blank(let place): return answer(in: place)?.answer?.value ?? ""
    }
  }

  /// The text being typed as it is on the page. Nil for blanks, and while it has no letters.
  public var typedNote: TextNote? { typedMark?.note }

  var typedMark: Mark? {
    guard let typing, typing.target == .text else { return nil }
    return page(typing.page)?[typing.mark]
  }

  /// The text being typed with other words, in the place and the size it has now.
  func typedNote(saying text: String) -> TextNote? {
    guard let typing, typing.target == .text, let page = page(typing.page) else { return nil }
    return draft?.note?.with(text, on: page.size)
  }

  /// Begins to type at a point, with the first line level with it.
  public func beginText(at point: CGPoint, on page: Page) {
    let text = textMark("", beside: point, on: page)
    type(in: text, on: page.id, isNew: true)
  }

  /// A text whose first line is level with a point. It looks like the print beside it, unless someone chose how.
  func textMark(_ text: String, beside point: CGPoint, on page: Page) -> Mark {
    let style = inHand.text.matches ? printedStyle(at: point, on: page) : nil
    let size = textSizeIsOwn ? nil : style.map { Self.size(like: $0.style) }
    let letters = size ?? CGFloat(inHand.text.size)
    var look = style?.look
    if textColourIsOwn { look?.colour = nil }
    let start = CGPoint(x: point.x, y: point.y + letters * 0.7)
    let mark = Mark.text(text, at: start, on: page, size: letters, look: look)
    return Mark(mark.kind, ink: inHand.text.colour?.ink)
  }

  /// How it is printed near a point. Where something was whited out, what was there is the model, also if it was bold.
  func printedStyle(at point: CGPoint, on page: Page) -> (style: PrintedStyle, look: PrintLook)? {
    let words = texts.words(on: page)
    let white = page.marks.last { $0.cover?.paper != nil && $0.frame.insetBy(dx: -3, dy: -3).contains(point) }
    if let style = white.flatMap({ words.style(in: $0.frame) }) { return (style, style.look) }
    guard var style = words.style(near: point) else { return nil }
    let look = style.regularLook
    // Beside a title nobody means to write another one.
    if let usual = words.usualStyle, style.size > usual.size * 1.3 { style.size = usual.size }
    return (style, look)
  }

  /// Goes on with text that is on the page.
  public func editText(_ id: Mark.ID) {
    guard let page = packet.page(with: id), let mark = page[id], mark.isText else { return }
    type(in: mark, on: page.id, isNew: false)
  }

  private func type(in mark: Mark, on page: Page.ID, isNew: Bool) {
    endTyping()
    letGo()
    draft = mark
    typing = Typing(target: .text, page: page, mark: mark.id, isNew: isNew)
    typingPace.rest()
    desk?.handChanged()
  }

  /// Takes what was typed. The text view and the model say the same after every letter. Returns false
  /// for what there is no room for. Nothing may be typed that then isn't on the page.
  @discardableResult
  public func type(_ text: String) -> Bool {
    guard let typing, hasRoom(for: text) else { return typing == nil }
    let before = typedText
    guard text != before else { return true }
    unsay(Self.noRoom)
    let gesture = typingPace.gesture(from: before, to: text)
    switch typing.target {
    case .blank(let place):
      fill(place, with: text, during: gesture)
    case .text:
      if typedMark != nil {
        change { try $0.setText(of: typing.mark, to: text, during: gesture) }
      } else if var mark = draft, let note = typedNote(saying: text), !text.isEmpty {
        mark.kind = .text(note)
        change { try $0.add(mark, to: typing.page, during: gesture) }
      }
    }
    return true
  }

  public func endTyping() {
    endRemark()
    guard typing != nil || activeBlank != nil else { return }
    let seen = typedMark
    let blank = activeBlank
    let gesture = typingPace.gesture
    (typing, activeBlank, draft) = (nil, nil, nil)
    typingPace.rest()
    if let blank { forgetIfUnused(blank) }
    // Nobody could see it, or take it away.
    if let seen, seen.note?.text.contains(where: { !$0.isWhitespace }) == false {
      change { $0.delete(marks: [seen.id], during: gesture) }
    }
    desk?.handChanged()
  }
}

extension Mark {
  var note: TextNote? { if case .text(let note) = kind { note } else { nil } }
}

extension Swatch {
  var ink: Mark.Ink {
    switch id {
    case Swatch.blue.id: .blue
    case Swatch.black.id: .black
    case Swatch.yellow.id: .yellow
    default: .pencil
    }
  }

  init?(_ ink: Mark.Ink) {
    switch ink {
    case .pencil: self = .rust
    case .blue: self = .blue
    case .black: self = .black
    case .yellow: self = .yellow
    case .pen: return nil
    }
  }
}
