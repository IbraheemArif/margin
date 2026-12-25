import AppKit
import CoreText
import MarginCore
import MarginUI

/// How somebody wants the answers on a form to look, where that isn't like the form itself.
///
/// It is one choice for the whole document. A form that was filled in with two sizes and three fonts looks as if nobody
/// had cared.
public struct FormLook: Codable, Equatable, Sendable {
  /// Whether whatever isn't chosen here is like the print of the form.
  public var matches = true
  public var look: PrintLook?
  public var size: CGFloat?

  public init() {}

  /// What was kept can say anything.
  var isUsable: Bool {
    (look?.font?.utf8.count ?? 0) <= Limits.nameLength && size.map { (4...200).contains($0) } ?? true
  }
}

extension [PageWord] {
  /// The look of the words that stand next to some places, such as the names of the blanks of a form. What is printed
  /// in between, such as a page of terms, doesn't count.
  func style(labelling places: [CGRect]) -> PrintedStyle? {
    let labels = places.prefix(60).compactMap { place -> PageWord? in
      let words = self.filter { $0.style != nil }.map { word -> (word: PageWord, across: CGFloat, along: CGFloat) in
        let across = Swift.max(word.area.minX - place.maxX, place.minX - word.area.maxX, 0)
        let along = Swift.max(word.area.minY - place.maxY, place.minY - word.area.maxY, 0)
        return (word, across, along * 1.5)
      }
      let near = words.filter { $0.across + $0.along < 60 }.min { $0.across + $0.along < $1.across + $1.along }
      // Names that stand in a column of their own can be a good way off, on the same line.
      return (near ?? words.filter { $0.along == 0 && $0.across < 260 }.min { $0.across < $1.across })?.word
    }
    return (labels.isEmpty ? self : labels).usualStyle
  }
}

extension DocumentModel {
  /// A blank, with the look that an answer in it gets.
  func dressed(_ blank: FormBlank, on page: Page) -> FormBlank {
    var blank = blank
    if !formLook.matches {
      (blank.look, blank.size) = (nil, nil)
    } else if let style = formStyle(of: page, beside: blank.area) {
      blank.take(style)
    }
    if let size = formLook.size {
      blank.size = size
      blank.writing?.size = size
    }
    if let chosen = formLook.look {
      var look = blank.look ?? PrintLook()
      if let font = chosen.font { look.font = font }
      if let colour = chosen.colour { look.colour = colour }
      look.isBold = chosen.isBold ?? look.isBold
      look.isItalic = chosen.isItalic ?? look.isItalic
      blank.look = look
    }
    return blank
  }

  /// The print beside the blanks of a page. On a scan it is as near as anybody can tell.
  ///
  /// - Parameter area: A blank that somebody made before the others were found. Only the print beside it says anything
  ///   then: most of the words of a form can be its small print.
  private func formStyle(of page: Page, beside area: CGRect) -> PrintedStyle? {
    if let known = formStyles[page.id], known.look == page.look { return known.style }
    let words = texts.words(on: page)
    guard !words.isEmpty else {
      texts.read(page)
      return nil
    }
    let places = (blanks[page.id] ?? []).filter { $0.kind != .tick }.map(\.area)
    guard !places.isEmpty else { return words.style(labelling: [area]) }
    let style = words.style(labelling: places)
    formStyles[page.id] = (page.look, style)
    return style
  }

  /// What the options say while somebody fills in a form: how the answer in hand looks, or the next one.
  var answerOptions: TextOptions {
    let next = activeBlank ?? firstBlank { $0.kind != .tick && $0.kind != .signature }
    guard let place = next, let page = page(place.page), let blank = blank(at: place) else {
      return TextOptions()
    }
    let there = answer(in: place)?.answer
    let look = there.map(\.look) ?? blank.look
    var size = blank.size ?? AnswerSetting.usualSize
    // Before the first letter it says how large that will be, so that the number doesn't change under it.
    let set = there?.place ?? engines.forms.placement(of: "1", in: blank, on: page).place
    if case .letters(_, let letters, _)? = set { size = letters }
    let font = Lettering.font(ofSize: 12, look)
    let traits = CTFontGetSymbolicTraits(font)
    let matches = formLook == FormLook() && look == dressed(blank, on: page).look
    // Without a colour of its own it is written with the pen. The ink of the form is none of those to choose from.
    let colour = look?.colour == nil ? Swatch.pen : matches ? nil : Swatch.forAnswers.first { $0.paper == look?.colour }
    var options = TextOptions(
      size: Int(size.rounded()), colour: colour, matches: matches,
      font: look?.font == nil ? nil : CTFontCopyFamilyName(font) as String)
    (options.isBold, options.isItalic) = (traits.contains(.traitBold), traits.contains(.traitItalic))
    return options
  }

  /// Every answer in the document gets the look that was chosen, as one step.
  func setAnswerOptions(_ new: TextOptions, from old: TextOptions) {
    let before = formLook
    var chosen = formLook
    if new.matches != old.matches {
      chosen = FormLook()
      chosen.matches = new.matches
    } else {
      let choices = new.choices(since: old)
      if choices.contains(.size) { chosen.size = CGFloat(new.size) }
      if !choices.isDisjoint(with: [.font, .bold, .italic, .colour]) {
        var look = new.applied(choices.subtracting([.colour]), to: chosen.look) ?? PrintLook()
        if choices.contains(.colour) { look.colour = new.colour?.paper }
        chosen.look = look
      }
    }
    formLook = chosen
    guard dressAnswers() else {
      formLook = before
      return sayThereIsNoRoom(in: activeBlank.map(Typing.Target.blank) ?? .text)
    }
    keepSoon()
    desk?.typedTextChanged()
    desk?.handChanged()
  }

  /// Sets what is written in every blank again. Returns false, and changes nothing, if something would be cut off.
  private func dressAnswers() -> Bool {
    var new: [(mark: Mark.ID, value: String, set: PlacedAnswer, blank: FormBlank)] = []
    for page in blankPages.compactMap({ page($0) }) {
      for blank in blanks(on: page) where blank.kind != .tick && blank.kind != .signature {
        guard let mark = answer(in: BlankPlace(page: page.id, blank: blank.id)), let answer = mark.answer else {
          continue
        }
        let set = engines.forms.placement(of: answer.value, in: blank, on: page)
        guard set.place != nil, set.remainder.isEmpty else { return false }
        new.append((mark.id, answer.value, set, blank))
      }
    }
    guard !new.isEmpty else { return true }
    typingPace.rest()
    // Pressing a button again and again is one thing to undo.
    let gesture = stylePace.next()
    change { packet in
      for (mark, value, set, blank) in new {
        guard let place = set.place else { continue }
        try packet.setAnswer(
          of: mark, to: value, at: place, in: set.area ?? blank.area, look: .some(blank.look), during: gesture)
      }
    }
    return true
  }
}

extension Swatch {
  /// The same colour, as it is kept with an answer.
  fileprivate var paper: PaperColour? {
    guard let parts = ink.colour.components, parts.count >= 3 else { return nil }
    let bytes = parts.prefix(3).map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
    return PaperColour(red: bytes[0], green: bytes[1], blue: bytes[2])
  }
}
