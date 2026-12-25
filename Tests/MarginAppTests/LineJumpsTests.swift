import CoreGraphics
import Testing

@testable import MarginApp

/// PDFKit's own arithmetic for letters beside each other, worked out from what it says of many lines, and the way back.
@Suite("Lines that PDFKit takes for one")
struct LineJumpsTests {
  /// A letter as it stands on the paper. A space has no height.
  private struct Letter {
    var left: CGFloat
    var right: CGFloat
    var foot: CGFloat
    var isSpace = false
    /// Put between two lines by PDFKit, and as high as the letter before it.
    var isItsOwn = false
  }

  /// What PDFKit says of them.
  private static func said(_ letters: [Letter]) -> [CGRect] {
    // A side that was moved over the other one stays where it is. So the width can be less than nothing.
    var boxes = letters.map { (from: $0.left, width: $0.right - $0.left) }
    func sides(_ index: Int) -> (left: CGFloat, right: CGFloat) {
      let (one, other) = (boxes[index].from, boxes[index].from + boxes[index].width)
      return (min(one, other), max(one, other))
    }
    for index in boxes.indices.dropLast() {
      let meeting = (sides(index).right + sides(index + 1).left) / 2
      boxes[index].width += meeting - sides(index).right
      let step = meeting - sides(index + 1).left
      boxes[index + 1].from += step
      boxes[index + 1].width -= step
    }
    return letters.indices.map { index in
      let (left, right) = sides(index)
      return CGRect(x: left, y: letters[index].foot, width: right - left, height: letters[index].isSpace ? 0 : 8)
    }
  }

  private struct Dice {
    var state: UInt64
    mutating func next(_ count: Int) -> Int {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((state >> 33) % UInt64(count))
    }
    mutating func between(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
      low + (high - low) * CGFloat(next(1_000)) / 1_000
    }
  }

  /// A few lines under each other, each beginning about where the others do, and now and then far to the right.
  private static func letters(_ dice: inout Dice, hasOwnSpaces: Bool) -> [Letter] {
    var letters: [Letter] = []
    let count = 2 + dice.next(4)
    for line in 0..<count {
      let steps: [CGFloat] = [0, 0, 0, -15, 6, 20, 150]
      var place: CGFloat = 72 + steps[dice.next(hasOwnSpaces ? 5 : 7)]
      let foot = 700 - CGFloat(line) * 9
      let words = 1 + dice.next(5)
      if !hasOwnSpaces, let last = letters.last {
        letters.append(Letter(left: last.right, right: place, foot: last.foot, isItsOwn: true))
      }
      for word in 0..<words {
        for _ in 0...(1 + dice.next(7)) {
          let width = dice.next(4) == 0 ? 3.4 : dice.between(4.8, 9.6)
          let sides = (place + dice.between(-0.2, 0.9), place + width - dice.between(-0.2, 0.9))
          letters.append(Letter(left: sides.0, right: sides.1, foot: foot))
          place += width
        }
        if word < words - 1 || hasOwnSpaces && line < count - 1 {
          letters.append(Letter(left: place, right: place + 3.4, foot: foot, isSpace: true))
          place += 3.4
        }
      }
    }
    // The space begins where the letter before it ends, and ends where the first one of the next line begins.
    for index in letters.indices where letters[index].isItsOwn { letters[index].right = letters[index + 1].left }
    return letters
  }

  @Test("Every letter is found again where it stands", arguments: [true, false])
  func back(hasOwnSpaces: Bool) {
    var dice = Dice(state: 11)
    var (tried, wide) = (0, 0)
    for _ in 0..<4_000 {
      let letters = Self.letters(&dice, hasOwnSpaces: hasOwnSpaces)
      let said = Self.said(letters)
      let jumps = LineJumps(said)
      for (index, letter) in letters.enumerated() where !letter.isSpace && !letter.isItsOwn {
        let place = jumps.places[index] ?? said[index]
        tried += 1
        // Two letters beside each other meet in the middle between them, which isn't the end of either.
        #expect(place.minX < letter.left + 0.9 && place.maxX > letter.right - 0.9, "\(letter) and not \(place)")
        if place.minX < letter.left - 1.2 || place.maxX > letter.right + 1.2 { wide += 1 }
      }
    }
    #expect(wide < tried / 200, "\(wide) of \(tried) reach over their neighbours")
  }

  @Test("Lines that lie apart stay as PDFKit says, whatever stands on them")
  func apart() {
    var dice = Dice(state: 5)
    for _ in 0..<500 {
      // One line for itself, with a gap in it as between two columns.
      var letters = Self.letters(&dice, hasOwnSpaces: false).prefix { $0.foot == 700 && !$0.isItsOwn }
      for index in letters.indices.suffix(3) {
        letters[index].left += 200
        letters[index].right += 200
      }
      let jumps = LineJumps(Self.said(Array(letters)))
      #expect(jumps.places.isEmpty && jumps.starts.isEmpty)
    }
  }

  @Test("Thousands of lines of a single letter come to an end, also with numbers that are none")
  func strange() {
    // As letters under each other, down the side of a page.
    let column = (0..<16_000).map { Letter(left: 72, right: 78, foot: 700 - CGFloat($0) * 0.04) }
    #expect(LineJumps(Self.said(column)).places.count <= column.count)
    let none = CGRect(x: CGFloat.nan, y: 0, width: CGFloat.infinity, height: -1)
    let odd = (0..<900).map { index -> CGRect in
      switch index % 4 {
      case 0: none
      case 1: .null
      case 2: .infinite
      default: CGRect(x: CGFloat(index), y: 700, width: 5, height: 8)
      }
    }
    #expect(LineJumps(odd).starts.count <= odd.count)
    #expect(LineJumps([]).places.isEmpty && LineJumps([none]).places.isEmpty)
  }
}
