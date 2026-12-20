import AppKit
import CoreText
import MarginCore
import MarginUI

// How typed text looks: like the page, or the way someone chose.

/// What someone can choose of it. The rest goes on matching the page.
enum TextChoice: Hashable { case size, colour, font, bold, italic, alignment, ground }

extension TextOptions {
  /// What is different from before, as choices somebody made.
  func choices(since old: TextOptions) -> Set<TextChoice> {
    var choices: Set<TextChoice> = []
    if size != old.size { choices.insert(.size) }
    if colour != old.colour { choices.insert(.colour) }
    if font != old.font { choices.insert(.font) }
    if isBold != old.isBold { choices.insert(.bold) }
    if isItalic != old.isItalic { choices.insert(.italic) }
    if alignment != old.alignment { choices.insert(.alignment) }
    if ground != old.ground { choices.insert(.ground) }
    return choices
  }

  @MainActor fileprivate var fontName: String? {
    font.flatMap { NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: 12)?.fontName }
  }

  /// Puts what was chosen in the place of what a text had.
  @MainActor func applied(_ choices: Set<TextChoice>, to look: PrintLook?) -> PrintLook? {
    var look = look ?? PrintLook()
    if choices.contains(.font) { look.font = fontName }
    if choices.contains(.bold) { look.isBold = isBold }
    if choices.contains(.italic) { look.isItalic = isItalic }
    if choices.contains(.colour) { look.colour = nil }
    return look == PrintLook() ? nil : look
  }
}

extension TextNote {
  /// The options that would make it look the way it does.
  func options(ink: Swatch?, matches: Bool) -> TextOptions {
    var shown = TextOptions(size: Int(size.rounded()), colour: look?.colour == nil ? ink : nil, matches: matches)
    let font = Lettering.font(ofSize: size, look)
    if look?.font != nil { shown.font = CTFontCopyFamilyName(font) as String }
    let traits = CTFontGetSymbolicTraits(font)
    (shown.isBold, shown.isItalic) = (traits.contains(.traitBold), traits.contains(.traitItalic))
    shown.alignment = TextOptions.Alignment(rawValue: alignment.rawValue) ?? .left
    shown.ground = TextOptions.Ground.allCases.first { $0.colour == ground } ?? .none
    return shown
  }

  func laidOut(like options: TextOptions) -> TextNote {
    var note = self
    note.alignment = TextAlignment(rawValue: options.alignment.rawValue) ?? .left
    note.ground = options.ground.colour
    return note
  }
}

extension TextOptions.Ground {
  var colour: PaperColour? {
    switch self {
    case .none: nil
    case .white: .white
    case .yellow: PaperColour(red: 255, green: 240, blue: 160)
    case .green: PaperColour(red: 214, green: 236, blue: 219)
    case .blue: PaperColour(red: 214, green: 228, blue: 246)
    }
  }
}

extension DocumentModel {
  /// A text whose first line is level with a point. It looks like the print beside it, unless someone chose how.
  func textMark(_ text: String, beside point: CGPoint, on page: Page) -> Mark {
    let chosen = inHand.text
    let style = chosen.matches ? printedStyle(at: point, on: page) : nil
    let size = textIsOwn.contains(.size) ? nil : style.map { Self.size(like: $0.style) }
    let letters = size ?? CGFloat(chosen.size)
    let start = CGPoint(x: point.x, y: point.y + letters * 0.7)
    let mark = Mark.text(text, at: start, on: page, size: letters, look: chosen.applied(textIsOwn, to: style?.look))
    let note = mark.note?.laidOut(like: chosen)
    return Mark(note.map { .text($0) } ?? mark.kind, ink: chosen.colour?.ink)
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

  /// Whether a text has the font of the print beside it.
  func matchesPrint(_ mark: Mark) -> Bool {
    guard let note = mark.note, let font = note.look?.font else { return false }
    guard let page = packet.page(with: mark.id) ?? typing.flatMap({ page($0.page) }) else { return false }
    return printedStyle(at: Self.beginning(of: note), on: page)?.look.font == font
  }

  /// The same text as somebody chose it to be, or in the look of the print beside it.
  func styled(_ mark: Mark, from old: TextOptions, to new: TextOptions, on page: Page) -> Mark {
    guard let note = mark.note else { return mark }
    var mark = mark
    let choices = new.choices(since: old)
    var size = choices.contains(.size) ? CGFloat(new.size) : nil
    var look = new.applied(choices, to: note.look)
    if new.matches != old.matches {
      let style = new.matches ? printedStyle(at: Self.beginning(of: note), on: page) : nil
      size = style.map { Self.size(like: $0.style) } ?? CGFloat(TextOptions().size)
      look = style?.look
    }
    if choices.contains(.colour), let ink = new.colour?.ink { mark.ink = ink }
    mark.kind = .text(note.with(size: size, look: .some(look), on: page.size).laidOut(like: new))
    return mark
  }

  private static func beginning(of note: TextNote) -> CGPoint {
    CGPoint(x: note.frame.minX, y: note.frame.maxY - note.size * 0.7)
  }

  static func size(like style: PrintedStyle) -> CGFloat { min(max((style.size * 2).rounded() / 2, 6), 72) }
}
