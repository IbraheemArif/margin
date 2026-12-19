import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Cuts typing into steps that Undo takes back one by one: a few words, and not letters or pages.
struct TypingPace {
  private var gesture: Packet.Gesture?
  private var last: Date = .distantPast
  private var wasDeleting = false
  private static let pause: TimeInterval = 1.2

  /// The gesture for going from one text to the next.
  mutating func gesture(from old: String, to new: String, now: Date = .now) -> Packet.Gesture {
    let isDeleting = new.utf16.count < old.utf16.count
    let beginsWord = old.last?.isWhitespace == true && new.last?.isWhitespace == false
    let isPaste = new.utf16.count > old.utf16.count + 1
    if let gesture, now.timeIntervalSince(last) < Self.pause, isDeleting == wasDeleting,
      !beginsWord, !isPaste
    {
      last = now
      return gesture
    }
    let next = Packet.Gesture()
    (gesture, last, wasDeleting) = (next, now, isDeleting)
    return next
  }

  /// The next letter begins a new step.
  mutating func rest() { gesture = nil }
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

  /// The text being typed as it is on the page. Nil for blanks, and while nothing was typed.
  public var typedNote: TextNote? {
    guard let typing, let mark = page(typing.page)?[typing.mark],
      case .text(let note) = mark.kind
    else { return nil }
    return note
  }

  /// Begins to type at a point, with its first line level with it.
  public func beginText(at point: CGPoint, on page: Page) {
    endTyping()
    selectedMark = nil
    let size = CGFloat(options.text.size)
    textStart = TextStart(point: CGPoint(x: point.x, y: point.y + size * 0.7), size: size)
    typing = Typing(target: .text, page: page.id, mark: UUID())
    typingPace.rest()
    desk?.handChanged()
  }

  /// Goes on with text that is on the page.
  public func editText(_ mark: Mark.ID) {
    guard let page = packet.page(with: mark), case .text = page[mark]?.kind else { return }
    endTyping()
    takeStyle(of: mark)
    selectedMark = nil
    typing = Typing(target: .text, page: page.id, mark: mark)
    typingPace.rest()
    desk?.handChanged()
  }

  /// Takes what was typed. The text view and the model say the same after every letter.
  public func type(_ text: String) {
    guard let typing, let page = page(typing.page) else { return }
    let before = typedText
    guard text != before else { return }
    let gesture = typingPace.gesture(from: before, to: text)
    switch typing.target {
    case .blank(let place):
      fill(place, with: text, during: gesture)
    case .text:
      if page[typing.mark] != nil {
        change { try $0.setText(of: typing.mark, to: text, during: gesture) }
      } else if !text.isEmpty {
        let made = Mark.text(text, at: textStart.point, on: page, size: textStart.size)
        let mark = Mark(made.kind, ink: options.text.colour.ink, id: typing.mark)
        change { try $0.add(mark, to: page.id, during: gesture) }
      }
    }
  }

  public func endTyping() {
    guard typing != nil || activeBlank != nil else { return }
    if let activeBlank { forgetIfUnused(activeBlank) }
    typing = nil
    activeBlank = nil
    typingPace.rest()
    desk?.handChanged()
  }
}

public struct TextStart: Equatable, Sendable {
  /// The top left corner of the first line.
  public var point = CGPoint.zero
  public var size = TextNote.usualSize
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
