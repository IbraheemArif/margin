import CoreGraphics
import CoreText
import Foundation
import MarginCore

/// Knows the blanks of the made-up sample documents, and makes one wherever someone clicks.
///
/// It stands in for the engine that finds blanks from what is printed, so on any other document a
/// person has to show where to write.
public struct SampleForms: FormReading {
  public init() {}

  private func form(on page: Page) -> Form? {
    // None of the samples is longer than that.
    guard let (file, index) = page.source, file.pageCount <= 3 else { return nil }
    let text = file.withPage(index) { $0.string ?? "" } ?? ""
    return Self.forms.first { $0.says.allSatisfy(text.contains) }
  }

  public func blanks(on page: Page) async throws -> [FormBlank] {
    guard let form = form(on: page) else { return [] }
    return form.blanks.map { blank in
      var blank = blank
      blank.area = blank.area.applying(page.fromFile)
      blank.cells = blank.cells.map { $0.applying(page.fromFile) }
      return blank
    }
  }

  public func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? {
    // All the blanks of the samples are known, and the rest of them is bare paper.
    guard form(on: page) == nil else { return nil }
    // People click on the line or a little above it. Nothing is known about how long it is, but it
    // ends before the next word and before the edge of the paper.
    let line = CGRect(
      x: point.x, y: point.y - 4, width: page.size.width - Self.edge - point.x, height: 20)
    let end = try await PDFKitReader().words(on: page).map(\.area).filter {
      $0.minX > point.x && $0.midY > line.minY && $0.midY < line.maxY
    }.map { $0.minX - 4 }.min()
    let longest = min(line.maxX, end ?? line.maxX) - point.x
    guard longest > 20, point.y > 10, point.y < page.size.height - 18 else { return nil }
    return FormBlank(
      id: "added " + UUID().uuidString, kind: .line,
      area: CGRect(
        x: point.x, y: line.minY, width: min(longest, Self.usualLength), height: line.height),
      name: "Added by you", isOptional: true, longest: longest)
  }

  /// What a blank that someone made is long before its words need more.
  private static let usualLength: CGFloat = 200
  private static let edge: CGFloat = 12

  // MARK: Where letters go

  public func placement(of text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer {
    let box = Upright(blank.area, turns: page.turn.count)
    switch blank.kind {
    case .tick:
      return PlacedAnswer(place: text.isEmpty ? nil : .tick(blank.area), carets: [])
    case .comb:
      return comb(text, blank.cells.map { Upright($0, turns: page.turn.count) }, box)
    case .line, .block, .signature:
      guard let longest = blank.longest else {
        return lines(text, in: box, isBlock: blank.kind == .block)
      }
      let least = min(longest, Self.usualLength)
      let needed = min(max(Self.width(text, Self.size) + 6, least), longest)
      let long = box.reaching(needed)
      var placed = lines(text, in: long, isBlock: false)
      placed.area = long.area
      return placed
    }
  }

  private static let size: CGFloat = 13
  private static let leastSize: CGFloat = 7

  private func lines(_ text: String, in box: Upright, isBlock: Bool) -> PlacedAnswer {
    let room = box.size.width - 4
    let count = isBlock ? max(Int(box.size.height / 24), 1) : 1
    var size = Self.size
    if !isBlock {
      // Small letters are a little wider than large ones made smaller, so this takes a few tries.
      var width = Self.width(text, size)
      while width > room, size > Self.leastSize {
        size = max(size * min(room / width, 0.99), Self.leastSize)
        width = Self.width(text, size)
      }
    }

    var runs: [Answer.Run] = []
    var carets: [CGRect] = []
    var rest = Substring(text)
    var number = 0
    // The caret goes to the next line with Return, and at the end of a full line only with the next
    // letter.
    var isNewLine = true
    while number < count, isNewLine || !rest.isEmpty {
      let end = isBlock ? rest.firstIndex(where: \.isNewline) : nil
      let line = rest[..<(end ?? rest.endIndex)]
      let part = Self.fitting(line, size, room, breaksWords: number == count - 1)
      rest = rest.dropFirst(part.count)
      let height = box.size.height / CGFloat(count)
      // Just above the printed line, so that the tails of letters cross it as in handwriting.
      let foot = CGPoint(x: 2, y: height * CGFloat(count - 1 - number) + 3.6)
      let set = Self.set(String(part), size)
      let from = isNewLine ? 0 : 1
      for index in from...max(part.utf16.count, from) where index <= part.utf16.count {
        let across = CTLineGetOffsetForStringIndex(set, index, nil)
        carets.append(box.caret(at: CGPoint(x: foot.x + across, y: foot.y), size))
      }
      if part.contains(where: { !$0.isWhitespace }) {
        runs.append(Answer.Run(String(part), at: box.seen(foot)))
      }
      number += 1
      isNewLine = part.count == line.count && end != nil
      // Where there is no next line, the break is left over like a word that has no room.
      if isNewLine, number < count, let after = rest.popFirst(), let last = carets.last {
        // Some line breaks count as two letters.
        carets += [CGRect](repeating: last, count: after.utf16.count - 1)
      }
    }
    return PlacedAnswer(
      place: runs.isEmpty ? nil : .letters(runs, size: size, angle: box.angle), carets: carets,
      remainder: String(rest))
  }

  private static func fitting(
    _ text: Substring, _ size: CGFloat, _ room: CGFloat, breaksWords: Bool
  ) -> Substring {
    guard width(String(text), size) > room + 0.01 else { return text }
    var part = text
    while !part.isEmpty, width(String(part), size) > room { part = part.dropLast() }
    if !breaksWords, let space = part.lastIndex(where: \.isWhitespace) { return part[...space] }
    return part
  }

  private func comb(_ text: String, _ cells: [Upright], _ box: Upright) -> PlacedAnswer {
    let font = Lettering.font(ofSize: Self.size)
    var runs: [Answer.Run] = []
    var carets: [CGRect] = []
    var rest = ""
    var next = 0
    for letter in text {
      let cell = cells[min(next, max(cells.count - 1, 0))]
      let foot = CGPoint(x: 0, y: (cell.size.height - CTFontGetCapHeight(font)) / 2)
      let before = cell.caret(at: CGPoint(x: 3, y: foot.y), Self.size)
      carets += [CGRect](repeating: before, count: letter.utf16.count)
      // Nobody writes the spaces and dashes of a number into squares.
      guard letter.isLetter || letter.isNumber else { continue }
      guard next < cells.count else {
        rest.append(letter)
        continue
      }
      let width = Self.width(String(letter), Self.size)
      runs.append(
        Answer.Run(
          String(letter), at: cell.seen(CGPoint(x: (cell.size.width - width) / 2, y: foot.y))))
      next += 1
    }
    if let last = cells.last {
      let isFull = next >= cells.count
      let cell = isFull ? last : cells[next]
      carets.append(
        cell.caret(
          at: CGPoint(
            x: isFull ? cell.size.width - 2 : 3,
            y: (cell.size.height - CTFontGetCapHeight(font)) / 2), Self.size))
    }
    return PlacedAnswer(
      place: runs.isEmpty ? nil : .letters(runs, size: Self.size, angle: box.angle),
      carets: carets, remainder: rest)
  }

  private static func set(_ text: String, _ size: CGFloat) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [.init(kCTFontAttributeName as String): Lettering.font(ofSize: size)]))
  }

  private static func width(_ text: String, _ size: CGFloat) -> CGFloat {
    CTLineGetTypographicBounds(set(text, size), nil, nil, nil)
  }
}

/// A box measured from its own lower left corner, as if the page hadn't been turned.
private struct Upright {
  let area: CGRect
  private let turns: Int
  let size: CGSize

  init(_ area: CGRect, turns: Int) {
    self.area = area
    self.turns = turns
    size =
      turns % 2 == 0 ? area.size : CGSize(width: area.height, height: area.width)
  }

  /// The same box, with its end somewhere else.
  func reaching(_ length: CGFloat) -> Upright {
    let (start, end) = (seen(.zero), seen(CGPoint(x: length, y: size.height)))
    let area = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x),
      height: abs(start.y - end.y))
    return Upright(area, turns: turns)
  }

  /// Which way writing runs on the page as it is seen.
  var angle: CGFloat { -CGFloat(turns) * .pi / 2 }

  func seen(_ point: CGPoint) -> CGPoint {
    switch turns {
    case 1: CGPoint(x: area.minX + point.y, y: area.maxY - point.x)
    case 2: CGPoint(x: area.maxX - point.x, y: area.maxY - point.y)
    case 3: CGPoint(x: area.maxX - point.y, y: area.minY + point.x)
    default: CGPoint(x: area.minX + point.x, y: area.minY + point.y)
    }
  }

  func caret(at foot: CGPoint, _ size: CGFloat) -> CGRect {
    let low = seen(CGPoint(x: foot.x, y: foot.y - size * 0.24))
    let high = seen(CGPoint(x: foot.x, y: foot.y + size * 0.94))
    return CGRect(
      x: min(low.x, high.x), y: min(low.y, high.y), width: abs(low.x - high.x),
      height: abs(low.y - high.y))
  }
}

extension SampleForms {
  private struct Form {
    /// Words that are on this page and on no other.
    let says: [String]
    let blanks: [FormBlank]
  }

  /// `top` is measured down from the top of a letter-size page, the way the samples are laid out.
  private static func area(_ x: CGFloat, top: CGFloat, _ width: CGFloat, _ height: CGFloat)
    -> CGRect
  {
    CGRect(x: x, y: 792 - top - height, width: width, height: height)
  }

  private static func comb(_ count: Int, in area: CGRect) -> [CGRect] {
    let width = area.width / CGFloat(count)
    return (0..<count).map {
      CGRect(x: area.minX + width * CGFloat($0), y: area.minY, width: width, height: area.height)
    }
  }

  private static let forms: [Form] = {
    let postcode = area(392, top: 199, 102.75, 20)
    let born = area(292, top: 257, 136.75, 20)
    let animal = FormBlank.Choice(id: "animal", name: "Cat or dog")
    return [
      Form(
        says: ["New patient", "Foundry Lane Animal Clinic"],
        blanks: [
          FormBlank(
            id: "name", kind: .line, area: area(40, top: 104, 322, 22), name: "Your name",
            detail: .name),
          FormBlank(
            id: "phone", kind: .line, area: area(392, top: 104, 180, 22), name: "Phone",
            detail: .phone),
          FormBlank(
            id: "address", kind: .line, area: area(40, top: 150, 532, 22), name: "Address",
            detail: .address),
          FormBlank(
            id: "city", kind: .line, area: area(40, top: 196, 322, 22), name: "City",
            detail: .city),
          FormBlank(
            id: "postcode", kind: .comb, area: postcode, cells: comb(6, in: postcode),
            name: "Postcode", detail: .postcode),
          FormBlank(
            id: "animal", kind: .line, area: area(40, top: 254, 212, 22), name: "Animal’s name"),
          FormBlank(
            id: "born", kind: .comb, area: born, cells: comb(8, in: born), name: "Date of birth"),
          FormBlank(
            id: "cat", kind: .tick, area: area(462, top: 261, 12, 12), name: "Cat", choice: animal),
          FormBlank(
            id: "dog", kind: .tick, area: area(512, top: 261, 12, 12), name: "Dog", choice: animal),
          FormBlank(
            id: "more", kind: .block, area: area(40, top: 300, 532, 48),
            name: "Anything we should know?", isOptional: true),
        ]),
      Form(
        says: ["What we agreed", "Agreement 2046"],
        blanks: [
          FormBlank(
            id: "tenant", kind: .signature, area: area(320, top: 594, 237, 38),
            name: "Your signature")
        ]),
    ]
  }()
}
