import CoreGraphics
import CoreText
import Foundation
import os

// Which words of a line belong together. In a table, on a form or on a bill several texts stand at one height, and whoever
// changes one of them means that one: *Twelve months* and not *For Twelve months*. The numbers come from the gaps in the
// papers of `Tests/Papers`, in the samples and in a W-9. Spaces of a paragraph with straight edges go up to 0.8 of the font
// size there, and the narrowest gaps between two cells begin at 1.04.

extension PrintedLine {
  /// The words that belong together, by their numbers, from the first one on the line to the last.
  ///
  /// - Parameters:
  ///   - others: The lines above and below it, if they belong to the same paragraph.
  ///   - isRuled: Whether a straight line runs through all of an area. It is only asked where there is little room.
  func pieces(beside others: [PrintedLine], isRuled: (CGRect) -> Bool) -> [Range<Int>] {
    let leads = leaders
    let least = words.indices.dropFirst().map(gap).min() ?? 0
    var pieces: [Range<Int>] = []
    var start = 0
    for index in words.indices.dropFirst() {
      let ends =
        if leads[index - 1] || leads[index] {
          leads[index - 1] != leads[index] || gap(before: index) > size(at: index) * Self.betweenDots
        } else {
          isApart(index, from: start, least, others, isRuled)
        }
      guard ends else { continue }
      pieces.append(start..<index)
      start = index
    }
    return pieces + [start..<words.count]
  }

  /// How many spaces stand before each word of a piece but the first, for writing it again. Where the words were set apart
  /// on purpose, such as after the number of an item, they begin where they did. The spaces of a paragraph with straight
  /// edges are one each.
  func spaces(in piece: Range<Int>) -> [Int] {
    let least = piece.dropFirst().map(gap).min() ?? 0
    return piece.dropFirst().map { index in
      let isMeant = index == piece.lowerBound + 1 && Self.isMarker(words[piece.lowerBound].text)
      let count = gap(before: index) / space(at: index)
      // Slanted letters reach into the space behind them, or leave some of it.
      return count > 1.7 && (isMeant || gap(before: index) > least * 1.6) ? min(Int(count.rounded()), 12) : 1
    }
  }

  // MARK: Gaps

  /// Of the font size: a gap as wide as this is none between two words.
  private static let wide: CGFloat = 1
  /// The same behind the number of an item, and between two words with spread letters.
  private static let wideBehindMarker: CGFloat = 1.8
  /// Between two dots of a row that leads to a number.
  private static let betweenDots: CGFloat = 3

  func gap(before index: Int) -> CGFloat { places[index].minX - places[index - 1].maxX }

  /// Of the larger one of a word and the one before it.
  private func size(at index: Int) -> CGFloat {
    func size(_ index: Int) -> CGFloat { words[index].size ?? places[index].height * 0.8 }
    return max(size(index - 1), size(index), 1)
  }

  private func space(at index: Int) -> CGFloat {
    max(FontWidths.width(of: " ", in: words[index].font) * size(at: index), 0.5)
  }

  private func isApart(
    _ index: Int, from start: Int, _ least: CGFloat, _ others: [PrintedLine], _ isRuled: (CGRect) -> Bool
  ) -> Bool {
    let (gap, size, space) = (gap(before: index), size(at: index), space(at: index))
    // The letters of a typewriter are as wide as its spaces, and people put two of these after a sentence.
    let endsSentence = words[index - 1].text.last.map { ".!?:".contains($0) } == true
    guard gap > max(size * Self.wide, space * 2.5) else {
      let isUsual = words.count > 2 && gap < least * 1.4 || endsSentence && gap < space * 2.5
      guard gap > max(size * 0.5, space * 1.6), !isUsual, turn == .none else { return false }
      return isRuled(CGRect(x: places[index].minX - gap, y: area.minY, width: gap, height: area.height))
    }
    if index == start + 1, Self.isMarker(words[start].text), gap <= size * Self.wideBehindMarker { return false }
    return !isSpread(at: index, gap, size)
      && !isStretched(at: index, gap, size, least * (endsSentence ? 2.3 : 1.4), others)
  }

  /// Whether the words on both sides are spread out, letter by letter, as in some headings: *R E N T   D U E*.
  private func isSpread(at index: Int, _ gap: CGFloat, _ size: CGFloat) -> Bool {
    func isLetter(_ index: Int) -> Bool { words[index].text.count == 1 && words[index].text.first?.isNumber == false }
    let before = words[..<index].indices.reversed().prefix(while: isLetter).last ?? index
    let after = words[index...].indices.prefix(while: isLetter).last ?? index - 1
    guard before < index, after >= index, after - before >= 2 else { return false }
    let gaps = (before + 1...after).map { self.gap(before: $0) }.sorted()
    let usual = gaps[(gaps.count - 1) / 2]
    return usual < size * 1.2 && gap <= max(size * Self.wideBehindMarker, usual * 3)
  }

  /// Whether the line was stretched to end where the others do. Then all of its spaces are about as wide, and the words of
  /// the line above or below stand where this one has its gap. In a table nothing stands there.
  private func isStretched(
    at index: Int, _ gap: CGFloat, _ size: CGFloat, _ most: CGFloat, _ others: [PrintedLine]
  ) -> Bool {
    guard gap < size * 4, gap <= most else { return false }
    let middle = places[index].minX - gap / 2
    return others.contains { other in
      abs(other.area.maxX - area.maxX) < size * 0.3 && abs(other.area.minX - area.minX) < size * 3
        && other.places.contains { $0.minX < middle && $0.maxX > middle }
    }
  }

  // MARK: Dots

  /// Which words are a row of dots or a line to write on, and lead from one text to another.
  private var leaders: [Bool] {
    var leads = [Bool](repeating: false, count: words.count)
    var start = 0
    while start < words.count {
      guard Self.weight(ofDots: words[start].text[...]) != nil else {
        start += 1
        continue
      }
      let end = words[start...].firstIndex { Self.weight(ofDots: $0.text[...]) == nil } ?? words.count
      let weight = words[start..<end].reduce(0) { $0 + (Self.weight(ofDots: $1.text[...]) ?? 0) }
      if weight >= Self.leastDots { for index in start..<end { leads[index] = true } }
      start = end
    }
    return leads
  }

  /// Fewer dots are what somebody left out.
  static let leastDots = 5

  /// How many dots there are, or nil if there is anything else. A line to write on says what it is with two strokes.
  static func weight(ofDots text: Substring) -> Int? {
    var weight = 0
    for letter in text {
      switch letter {
      case ".", "·", "\u{2024}", "-", "–", "—", "=": weight += 1
      case "‥": weight += 2
      case "_", "…": weight += 3
      default: return nil
      }
    }
    return weight
  }
}

/// How wide letters are, in font sizes. The same few fonts and letters are asked for on every page.
enum FontWidths {
  private struct Letter: Hashable {
    let text: String
    let font: String
  }

  private static let known = OSAllocatedUnfairLock<[Letter: CGFloat]>(initialState: [:])

  /// - Parameter font: Its PostScript name. Without one it is a plain font.
  static func width(of text: String, in font: String?) -> CGFloat {
    let letter = Letter(text: text, font: font ?? "Helvetica")
    if let width = known.withLock({ $0[letter] }) { return width }
    // Another font takes the place of one that doesn't have the letter, as it does on the page.
    let line = CTLineCreateWithAttributedString(
      Lettering.attributed(text, size: 100, PrintLook(font: letter.font), colour: nil))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil) / 100
    known.withLock {
      if $0.count > 5_000 { $0 = [:] }
      $0[letter] = width
    }
    return width
  }
}

/// Straight lines that run up the page between two texts, as round the cells of a table, and edges between two grounds. The
/// page is only looked at once somebody asks, and nearly no page is.
final class RulesOfPage {
  private let page: Page
  private lazy var pixels = Self.picture(of: page)

  init(_ page: Page) { self.page = page }

  private static let scale: CGFloat = 3
  /// So much lighter or darker than the ground is something that people see.
  private static let faintest = 10
  /// A page that is larger than this is a plan, and takes too long.
  private static let mostPixels: CGFloat = 12_000_000

  private struct Picture {
    let pixels: [UInt8]
    let (width, height): (Int, Int)
  }

  private static func picture(of page: Page) -> Picture? {
    guard page.size.width * page.size.height * scale * scale <= mostPixels else { return nil }
    let (width, height) = (Int(page.size.width * scale), Int(page.size.height * scale))
    guard width > 0, height > 0 else { return nil }
    var pixels = [UInt8](repeating: 255, count: width * height)
    let isDrawn = pixels.withUnsafeMutableBytes { memory -> Bool in
      guard
        let context = CGContext(
          data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      context.scaleBy(x: scale, y: scale)
      return page.drawSheet(in: context)
    }
    return isDrawn ? Picture(pixels: pixels, width: width, height: height) : nil
  }

  /// Whether one of them runs through all of an empty place between two words.
  func parts(_ gap: CGRect) -> Bool {
    guard let picture = pixels else { return false }
    // Letters reach a little beyond where they are said to end, and are never as high as their line.
    let place = gap.insetBy(dx: min(gap.width * 0.15, 1), dy: gap.height * 0.08)
    let columns = (Int((place.minX * Self.scale).rounded(.up))..<max(Int(place.maxX * Self.scale), 0))
      .clamped(to: 0..<picture.width)
    let top = CGFloat(picture.height) / Self.scale
    let rows = (Int((top - place.maxY) * Self.scale)..<max(Int((top - place.minY) * Self.scale), 0))
      .clamped(to: 0..<picture.height)
    guard columns.count >= 3, rows.count >= 6 else { return false }
    func shade(_ row: Int, _ column: Int) -> Int { Int(picture.pixels[row * picture.width + column]) }
    let ground = columns.map { shade(rows.lowerBound, $0) }.sorted()[columns.count / 2]
    return columns.contains { column in rows.allSatisfy { abs(shade($0, column) - ground) > Self.faintest } }
  }
}
