import CoreGraphics
import FormReading
import Foundation
import MarginCore

/// Room for an answer that has a label and no frame of its own.
///
/// The rules that find blanks look for lines and boxes. Many forms of an office print *Date* in the corner of a wide
/// cell that it shares with something else, with nothing but a short stroke between the two. This looks at each label
/// that asks for something known, and at how much empty paper there is under it or behind it. It is only asked about
/// pages where other blanks were found.
struct LabelledRoom {
  private let page: Page
  private let ink: InkedPage

  init?(_ page: Page) {
    guard let ink = InkedPage(page) else { return nil }
    self.page = page
    self.ink = ink
  }

  /// - Parameter known: The blanks that were found already.
  func blanks(among words: [PageWord], besides known: [CGRect]) -> [FormBlank] {
    var found: [FormBlank] = []
    // Whatever is said about one is still about it after the page was turned or cropped.
    let toFile = page.fromFile.inverted()
    for label in Self.labels(in: words) {
      guard let asks = Asked(label.text) else { continue }
      let reach = CGRect(
        x: label.area.minX - 4, y: label.area.minY - 30, width: label.area.width + 130, height: label.area.height + 30)
      // What only comes up to the label belongs to the one before it.
      guard !(known + found.map(\.area)).contains(where: { $0.intersection(reach).width > 4 }) else { continue }
      guard let area = roomUnder(label.area) ?? roomBehind(label.area) else { continue }
      let middle = CGPoint(x: area.midX, y: area.midY).applying(toFile)
      var blank = FormBlank(
        id: BlankName(.paper, at: middle, isStraight: page.hasOriginal).text, kind: .line, area: area,
        name: label.text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")), detail: asks.detail)
      if asks.isDate { blank.date = DateAsked(label: label.text, printed: label.text) }
      blank.writing = FormBlank.Writing(inRoom: area.height)
      found.append(blank)
    }
    return found
  }

  /// What a label asks for. Nil for everything that isn't clear by itself.
  private struct Asked {
    var isDate = false
    var detail: DetailKind?

    init?(_ text: String) {
      let words = text.lowercased().split { !$0.isLetter }.map(String.init)
      if words == ["signed", "at"] || words == ["signed", "in"] || words == ["place"] {
        detail = .city
        return
      }
      switch Blank.Purpose(label: text) {
      case .date: isDate = true
      case .city: detail = .city
      case .postcode: detail = .postcode
      case .phone: detail = .phone
      case .email: detail = .email
      case .address: detail = .address
      case .name: detail = .name
      default: return nil
      }
    }
  }

  /// Words that stand together, with a gap before and after them. A sentence is no label.
  static func labels(in words: [PageWord]) -> [(text: String, area: CGRect)] {
    var labels: [(text: String, area: CGRect, line: Int, count: Int)] = []
    for word in words {
      if let last = labels.last, last.line == word.line,
        (-1...max(word.area.height * 0.7, 5)).contains(word.area.minX - last.area.maxX)
      {
        labels[labels.count - 1] = (last.text + " " + word.text, last.area.union(word.area), word.line, last.count + 1)
      } else {
        labels.append((word.text, word.area, word.line, 1))
      }
    }
    return labels.filter { $0.count <= 5 && $0.text.count <= 40 && $0.area.height < 16 }.map { ($0.text, $0.area) }
  }

  private static let least = CGSize(width: 46, height: 11)

  /// Between a label and the next thing under it, which has to be a line.
  private func roomUnder(_ label: CGRect) -> CGRect? {
    let top = label.minY - 0.5
    let probe = min(max(label.width * 0.6, 24), 60)
    guard let foot = ink.firstInk(under: top, from: label.minX, to: label.minX + probe, within: 46),
      top - foot >= Self.least.height, ink.isLine(at: foot, from: label.minX, to: label.minX + 40)
    else { return nil }
    let band = (foot + 1.5)...(top - 1)
    let right =
      ink.firstInk(rightOf: label.minX, between: band, within: 260)
      ?? min(label.minX + 180, ink.endOfLine(at: foot, from: label.minX) + 3)
    let width = right - 3 - label.minX
    guard width >= Self.least.width else { return nil }
    return CGRect(x: label.minX, y: foot + 1, width: width, height: min(top - foot - 1, 24))
  }

  /// On the same line, if there is a line or an edge under it.
  private func roomBehind(_ label: CGRect) -> CGRect? {
    // Over the line that the label stands on, which may be right under it.
    let band = (label.minY + 2.5)...(label.minY + 11)
    let start = label.maxX + 4
    let next = ink.firstInk(rightOf: start, between: band, within: 320)
    let reach = min((next ?? start + 180) - 4 - start, 60)
    guard reach >= Self.least.width,
      let foot = ink.firstInk(under: label.minY + 2, from: start + 4, to: start + reach, within: 11),
      ink.isLine(at: foot, from: start + 4, to: start + reach)
    else { return nil }
    // Where nothing else comes, it goes no further than the line under it.
    let right = next ?? min(start + 180, ink.endOfLine(at: foot, from: start + 4) + 4)
    let width = right - 4 - start
    guard width >= Self.least.width else { return nil }
    return CGRect(x: start, y: foot + 1, width: width, height: max(label.maxY - foot, Self.least.height))
  }
}

/// Where something is printed on a page, without any marks. It is measured like the page.
private struct InkedPage {
  private let dark: [Bool]
  private let width: Int
  private let height: Int
  private static let scale: CGFloat = 2

  init?(_ page: Page) {
    width = Int((page.size.width * Self.scale).rounded(.up))
    height = Int((page.size.height * Self.scale).rounded(.up))
    guard width > 0, height > 0, width * height <= 12_000_000,
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: Self.scale, y: Self.scale)
    guard page.drawSheet(in: context) else { return nil }
    context.flush()
    guard let memory = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    // Soft grounds are paper. Lines and letters are darker by far.
    dark = (0..<width * height).map { memory[$0] < 190 }
  }

  /// The first row of memory is the top of the page.
  private func isDark(_ x: Int, _ y: Int) -> Bool {
    x >= 0 && x < width && y >= 0 && y < height && dark[(height - 1 - y) * width + x]
  }

  private func pixel(_ value: CGFloat) -> Int { Int((value * Self.scale).rounded(.down)) }

  /// How high the first thing under a place is.
  func firstInk(under top: CGFloat, from left: CGFloat, to right: CGFloat, within reach: CGFloat) -> CGFloat? {
    let columns = pixel(left)...max(pixel(right), pixel(left))
    for row in stride(from: pixel(top), through: max(pixel(top - reach), 0), by: -1)
    where columns.contains(where: { isDark($0, row) }) {
      return CGFloat(row + 1) / Self.scale
    }
    return nil
  }

  func firstInk(rightOf left: CGFloat, between band: ClosedRange<CGFloat>, within reach: CGFloat) -> CGFloat? {
    let rows = pixel(band.lowerBound)...max(pixel(band.upperBound), pixel(band.lowerBound))
    for column in pixel(left)...min(pixel(left + reach), width - 1)
    where rows.contains(where: { isDark(column, $0) }) {
      return CGFloat(column) / Self.scale
    }
    return nil
  }

  /// Where a line ends that runs through a place. It may have been drawn in pieces that nearly touch.
  func endOfLine(at height: CGFloat, from left: CGFloat) -> CGFloat {
    let row = pixel(height)
    var (end, column) = (pixel(left), pixel(left))
    while column < width, column - end <= 3 {
      if (-2...1).contains(where: { isDark(column, row + $0) }) { end = column }
      column += 1
    }
    return CGFloat(end + 1) / Self.scale
  }

  /// Whether what is there runs all the way, as letters never do.
  func isLine(at height: CGFloat, from left: CGFloat, to right: CGFloat) -> Bool {
    let columns = pixel(left)...max(pixel(right), pixel(left))
    return (-2...1).contains { offset in
      let row = pixel(height) + offset
      return columns.count { isDark($0, row) } >= columns.count * 9 / 10
    }
  }
}
