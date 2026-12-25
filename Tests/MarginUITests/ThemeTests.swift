import AppKit
import SwiftUI
import Testing

@testable import MarginUI

@Suite("Colour, type and movement")
struct ThemeTests {
  static let plain = Theme()
  static let contrast = Theme(increasesContrast: true)

  @Test("A hex value comes back as it was written")
  func hex() {
    let tint = Tint(0x182F25)
    #expect(tint.red * 255 == 0x18 && tint.green * 255 == 0x2F && tint.blue * 255 == 0x25)
    #expect(abs(Tint(0xFFFFFF).contrast(on: Tint(0x000000)) - 21) < 0.001)
    #expect(abs(Tint(0xFFFFFF).contrast(on: Tint(0xFFFFFF)) - 1) < 0.001)
  }

  /// Every pair of words and ground the views draw, at the place where the ground is least kind to it.
  static func pairs(_ theme: Theme) -> [(name: String, words: Tint, ground: Tint)] {
    let margin = theme.margin
    // Words on the margin begin here, where the ground still goes darker towards the fold.
    let fold = Palette.marginNear.mixed(with: Palette.margin, by: (Measure.noteLeading - 12) / (44 - 12))
    let here = margin.chosen.over(fold)
    let lit = margin.hovered.over(fold)
    return [
      ("name in the bar", theme.text, Palette.bar),
      ("status in the bar", theme.faint, Palette.bar),
      ("that the work isn't saved", Palette.pencilOnGreen, Palette.bar),
      ("status under the pointer", theme.toolText, Palette.line.opacity(0.1).over(Palette.raised)),
      ("zoom", theme.soft, Palette.bar),
      ("page number", theme.faint, Palette.desk),
      ("recent document's status", theme.faint, Palette.desk),
      ("paragraph on the lit desk", theme.soft, Palette.deskLit),
      ("note", margin.text, fold),
      ("name of a blank, suggestion, quote and page number", margin.soft, fold),
      ("the same under the pointer", margin.soft, lit),
      ("active note, and the line that is read", margin.text, here),
      ("Use and other words that do something", margin.link, Palette.margin),
      ("the same, in the head", margin.link, fold),
      ("the same beside an active note", margin.link, margin.chosen.over(Palette.margin)),
      ("remark", margin.pen, fold),
      ("remark that is written", margin.pen, lit),
      ("hint in the field for it", margin.hint, lit),
      ("arrow to a blank", margin.rust, fold),
      ("button on the margin", margin.text, Palette.margin),
      ("button on the margin, pressed", margin.text, margin.pressed.over(Palette.margin)),
      ("tick in a box", Palette.cream, Palette.ink),
      ("tick of a chosen note", Palette.cream, Palette.deep),
      ("tool", theme.toolText, Palette.bar),
      ("tool in hand", .white, Palette.plate),
      ("tool in hand, at its foot", .white, Palette.plateFoot),
      ("hint", theme.soft, Palette.shade.opacity(0.2).over(Palette.bar)),
      ("chosen tool", Palette.ink, Palette.cream),
      ("heading, second line and key on a card", theme.softOnRaised, Palette.raised),
      ("the same under the pointer", theme.toolText, Palette.line.opacity(0.1).over(Palette.raised)),
      ("a kind that stays, under the pointer", theme.toolText, Palette.line.opacity(0.1).over(Palette.raised)),
      ("a kind that goes, under the pointer", theme.text, Palette.sage.opacity(0.25).over(Palette.raised)),
      ("chosen option", theme.text, Palette.sage.opacity(0.2).over(Palette.raised)),
      ("message's second line", theme.toolText, Palette.raised),
      ("cream button, pressed", Palette.ink, Palette.cream.mixed(with: Palette.ink, by: 0.14)),
      ("deep button", Palette.cream, Palette.deep),
      ("deep button that can't be pressed", Palette.dimmed, Palette.deep.opacity(0.14).over(Palette.paper)),
      ("the same on the margin", Palette.dimmed, Palette.deep.opacity(0.14).over(Palette.margin)),
      ("cream button that can't be pressed", Palette.soft, Palette.line.opacity(0.14).over(Palette.bar)),
      ("outlined button that can't be pressed", Palette.dimmed, Palette.paper),
      ("the same on the margin", Palette.dimmed, Palette.margin),
      ("the same on green", Palette.soft, Palette.bar),
      ("the same on a brighter green", Palette.soft, Palette.deskLit),
      ("what can't be undone", Palette.marginRust, Palette.paper),
      ("the same under the pointer", Palette.marginRust, Palette.marginRust.opacity(0.08).over(Palette.paper)),
      ("the same, pressed", Palette.marginRust, Palette.marginRust.opacity(0.16).over(Palette.paper)),
      ("deep button under the pointer", Palette.cream, Palette.deep.mixed(with: Palette.raised, by: 0.5)),
      ("words on paper", Palette.ink, Palette.paper),
      ("soft words on paper", theme.paperSoft, Palette.paper),
      ("soft words at the foot of a sheet", theme.paperSoft, Palette.paperFoot),
      ("a line that needs a look", Palette.pencil, Palette.paper),
      ("an answer", Palette.pen, Palette.paper),
    ]
  }

  @Test("Text on its ground is at least 4.5 to 1", arguments: [plain, contrast])
  func textContrast(theme: Theme) {
    for pair in Self.pairs(theme) {
      let ratio = pair.words.contrast(on: pair.ground)
      #expect(ratio >= 4.5, "\(pair.name) is \(ratio)")
    }
  }

  @Test("The focus ring can be seen on its ground")
  func focusContrast() {
    for ground in [Palette.bar, Palette.desk, Palette.raised] {
      #expect(Ground.green.focus.contrast(on: ground) >= 3)
    }
    for ground in [Palette.paper, Palette.paperFoot] {
      #expect(Ground.paper.focus.contrast(on: ground) >= 3)
    }
    for ground in [Palette.margin, Palette.marginNear, Palette.marginEdge] {
      #expect(Ground.warm.focus.contrast(on: ground) >= 3)
      #expect(Self.plain.margin.rust.contrast(on: ground) >= 3)
    }
    // A box that isn't ticked is seen by its edge alone.
    #expect(Self.plain.margin.box.contrast(on: Palette.margin) >= 3)
  }

  @Test("What is round a button, and the line of a field, is at least 3 to 1", arguments: [plain, contrast])
  func outlines(theme: Theme) {
    #expect(theme.paperOutline.contrast(on: Palette.paper) >= 3)
    #expect(theme.signatureLine.contrast(on: Palette.paper) >= 3)
    #expect(theme.margin.outline.contrast(on: Palette.margin) >= 3)
    #expect(theme.footOutline.contrast(on: Palette.paperFoot) >= 3)
    #expect(theme.padLine.contrast(on: Palette.paper) >= 3.2)
    // What is lit is seen by the line round it, and the words on it can be read.
    let lit = Palette.find.opacity(theme.increasesContrast ? 0.2 : 0.14).over(Palette.paper)
    #expect(Palette.find.contrast(on: lit) >= 3 && theme.paperSoft.contrast(on: lit) >= 4.5)
  }

  @Test("Increase Contrast makes the hairlines stronger and soft text plain")
  func increasedContrast() {
    #expect(Self.contrast.hairline.alpha == Self.plain.hairline.alpha * 2)
    #expect(Self.contrast.soft == Palette.text)
    #expect(Self.contrast.paperSoft == Palette.ink)
    #expect(Self.contrast.margin.soft == Palette.ink && Self.contrast.margin.hint == Palette.ink)
    #expect(Self.contrast.margin.hairline.contrast(on: Palette.margin) >= 3)
    let lines: [KeyPath<Theme, Tint>] = [\.paperLine, \.paperOutline, \.signatureLine, \.keyOutline]
    for line in lines {
      let (usual, strong) = (Self.plain[keyPath: line], Self.contrast[keyPath: line])
      #expect(strong.contrast(on: Palette.paper) > usual.contrast(on: Palette.paper) + 0.8)
    }
    #expect(Self.contrast.margin.outline.contrast(on: Palette.margin) > 4.5)
  }

  @Test("Reduce Transparency mixes the same colour beforehand")
  func mixing() {
    let mixed = Palette.sage.opacity(0.2).over(Palette.raised)
    #expect(mixed.alpha == 1)
    #expect(abs(mixed.red - (Palette.raised.red * 0.8 + Palette.sage.red * 0.2)) < 0.0001)
  }

  @Test("Movements last as long as the design says")
  func durations() {
    #expect(Motion.allCases.map(\.seconds) == [0.09, 0.14, 0.32, 0.42, 0.38, 0.24, 0.18])
    #expect(Motion.fade == 0.12)
  }

  @Test("Reduce Motion leaves out changes of place and shortens the rest to a fade")
  func reducedMotion() {
    let still = Theme(reducesMotion: true)
    for motion in Motion.allCases {
      #expect(still.movement(motion) == nil)
      #expect(still.animation(motion) == .easeOut(duration: 0.12))
      #expect(Self.plain.movement(motion) != nil)
    }
  }

  @Test("The display font is found, registered and drawn for its size")
  func displayFont() throws {
    #expect(DisplayFont.isRegistered)
    let small = DisplayFont.font(size: 27)
    let large = DisplayFont.font(size: 78)
    #expect(small.familyName == "Margin Display" || small.fontName.hasPrefix("MarginDisplay"))
    let axis = NSNumber(value: 0x6F70_737A)
    let variation = try #require(CTFontCopyVariation(large) as? [NSNumber: NSNumber])
    #expect(variation[axis]?.doubleValue == 60)
  }

  @Test("The display font has every letter the English words need")
  func displayLetters() {
    let words = Words.english
    let lines = [
      words.margin.leftToFill(0), words.margin.leftToFill(1), words.margin.leftToFill(17), words.margin.leftToFill(240),
      words.look.title, words.look.attentionTitle, words.look.failedTitle, words.signature.title,
      words.signature.noneKept, words.details.title, words.settings.kept, words.settings.nothingKept,
      words.settings.signatures, words.settings.everythingQuestion, words.finished.question, words.again.title,
    ]
    let font = DisplayFont.font(size: 27)
    let letters = Array((lines + words.empty.headline).joined().utf16)
    var glyphs = [CGGlyph](repeating: 0, count: letters.count)
    #expect(CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count))
  }

  @Test("Sizes follow the design")
  func sizes() {
    #expect(Measure.bar == 52 && Measure.margin == 296)
    let (usual, large) = (PagesSize.usual, PagesSize.large)
    #expect(usual.strip == 132 && usual.thumb == 92 && large.strip == 212 && large.thumb == 150)
    #expect(PagesSize.fitting(CGSize(width: 1750, height: 980)) == large)
    #expect(PagesSize.fitting(CGSize(width: 1749, height: 980)) == usual)
    #expect(PagesSize.fitting(CGSize(width: 2505, height: 979)) == usual)
    #expect(
      Measure.margin(in: Measure.openingWindow) == 296 && Measure.margin(in: CGSize(width: 2505, height: 1303)) == 400)
    #expect(Measure.margin(in: CGSize(width: 2505, height: 900)) == 296)
    #expect(Corner.margin == 16)
    #expect(Corner.small == 6 && Corner.large == 8 && Corner.tool == 10 && Corner.sheet == 18)
    #expect(Corner.message == 15 && Corner.card == 16)
    #expect(MarginButton.Size.small.height >= 28)
  }

  @Test("Larger text makes controls higher, and the button still fits the bar")
  func largerText() {
    let large = Theme(textScale: 1.45)
    #expect(large.grown(32) > 32)
    #expect(large.grown(32) < Measure.bar - 8)
    #expect(large.icon(20) > 20)
  }
}
