import CoreGraphics

/// Tells a scan from a page that was drawn, and whether the words on it can be had without looking at it.
///
/// A picture as large as the page says little. Scanners save pages in strips, letterheads lie behind drawn
/// forms, and programs type numbers on top of scans or hide the words they recognized behind them. So what can
/// be seen is compared with what the page says is there.
struct PageKind {
  /// Most of the page is covered by pictures.
  private(set) var hasBackdrop = false
  /// What has to be read on this page is in those pictures.
  private(set) var isScan = false
  /// The letters that come with the page leave out most of those that can be seen.
  private(set) var lacksWords = false
  /// The letters that come with the page are the work of a program that read the scan.
  private(set) var hasHiddenWords = false

  init(_ shapes: Shapes, on page: CGRect) {
    let map = PictureMap(shapes.pictures, on: page)
    hasBackdrop = map.coverage > 0.5
    let hidden = shapes.typed.filter { map.hides($0) }.reduce(0) { $0 + $1.count }
    let all = shapes.typed.reduce(0) { $0 + $1.count }
    hasHiddenWords = hidden * 2 > all
    isScan = hasBackdrop
  }

  /// Compares what can be seen with the letters and shapes the page itself has.
  mutating func compare(_ picture: Picture, with letters: [Letter], and shapes: Shapes) {
    let marks = picture.marks()
    let words = Bands(letters.map(\.rect).filter { !$0.isNull }) { $0 }
    let unread = marks.filter { words.touching($0).isEmpty }
    lacksWords = unread.count * 10 > marks.count * 4 && unread.count > 12
    guard hasBackdrop else { return }

    let isDrawnItself = !hasHiddenWords && letters.count + shapes.count > 0
    let drawn = Bands(shapes.areas) { $0 }
    let unexplained = unread.count { drawn.touching($0).isEmpty }
    isScan = !isDrawnItself || unexplained > max(8, marks.count / 5)
  }
}

/// Which parts of a page lie under pictures.
private struct PictureMap {
  private static let side = 64
  private let page: CGRect
  private var isCovered = [Bool](repeating: false, count: side * side)
  /// When each part was last covered by a picture that lets nothing through.
  private var lastHidden = [Int](repeating: 0, count: side * side)

  var coverage: Double { Double(isCovered.count { $0 }) / Double(isCovered.count) }

  init(_ pictures: [Shown], on page: CGRect) {
    self.page = page
    let width = page.width / CGFloat(Self.side)
    let height = page.height / CGFloat(Self.side)
    for picture in pictures {
      let area = picture.area
      // A part counts where its middle is covered.
      let columns = Self.parts(from: (area.minX - page.minX) / width, to: (area.maxX - page.minX) / width)
      let rows = Self.parts(from: (area.minY - page.minY) / height, to: (area.maxY - page.minY) / height)
      for row in rows {
        for column in columns {
          isCovered[row * Self.side + column] = true
          if picture.hidesWhatIsBelow { lastHidden[row * Self.side + column] = picture.order }
        }
      }
    }
  }

  private static func parts(from: CGFloat, to: CGFloat) -> Range<Int> {
    func place(_ value: CGFloat) -> Int { Int(max(0, min(CGFloat(side), (value - 0.5).rounded(.up)))) }
    let (low, high) = (place(from), place(to))
    return low..<max(low, high)
  }

  func hides(_ typed: Typed) -> Bool {
    if typed.isHidden { return true }
    let column = (typed.place.x - page.minX) / page.width * CGFloat(Self.side)
    let row = (typed.place.y - page.minY) / page.height * CGFloat(Self.side)
    guard (0..<CGFloat(Self.side)).contains(column), (0..<CGFloat(Self.side)).contains(row) else { return false }
    return lastHidden[Int(row) * Self.side + Int(column)] > typed.order
  }
}

extension Shapes {
  /// Where the page itself has drawn something.
  fileprivate var areas: [CGRect] {
    level.map { $0.levelRect().insetBy(dx: -1, dy: -1) }
      + upright.map { CGRect(x: $0.near - 1, y: $0.lo - 1, width: $0.thickness + 2, height: $0.length + 2) }
      + (frames + fills).map { $0.rect.insetBy(dx: -1.5, dy: -1.5) } + drawings
  }
}

extension Picture {
  /// Small squares of the page where ink comes and goes both along and down. Letters do that, lines don't.
  func marks() -> [CGRect] {
    let side = max(5, Int((5 * scale).rounded()))
    let pageTop = CGFloat(height) / scale
    let least = side * 3 / 4
    var found: [CGRect] = []
    pixels.withUnsafeBufferPointer { pixels in
      for top in stride(from: 0, to: height - side, by: side) {
        for left in stride(from: 0, to: width - side, by: side) {
          var along = 0
          var down = 0
          for row in top..<(top + side) {
            let start = row * width
            for column in left..<(left + side) {
              let here = Int(pixels[start + column])
              if abs(Int(pixels[start + column + 1]) - here) > 40 { along += 1 }
              if abs(Int(pixels[start + width + column]) - here) > 40 { down += 1 }
            }
          }
          guard along >= least, down >= least else { continue }
          found.append(
            CGRect(
              x: CGFloat(left) / scale, y: pageTop - CGFloat(top + side) / scale, width: CGFloat(side) / scale,
              height: CGFloat(side) / scale))
        }
      }
    }
    return found
  }
}
