import CoreGraphics
import PDFKit

/// The page as a reader sees it: turned upright, cropped, straightened, in points from the bottom left.
///
/// All the reading happens here. Answers are turned back into page points at the very end.
struct PageSpace {
  let size: CGSize
  let fromPage: CGAffineTransform
  let toPage: CGAffineTransform

  var bounds: CGRect { CGRect(origin: .zero, size: size) }
  /// The direction an upright reader calls "right", measured in page points.
  var angle: CGFloat { atan2(toPage.b, toPage.a) }

  init(_ page: PDFPage) throws {
    let media = page.bounds(for: .mediaBox).standardized
    var shown = page.bounds(for: .cropBox).standardized.intersection(media)
    if shown.isNull || shown.width < 1 || shown.height < 1 { shown = media }
    let edges = [shown.minX, shown.minY, shown.maxX, shown.maxY]
    guard edges.allSatisfy({ $0.isFinite && abs($0) <= Limits.pageOffset }),
      (1...Limits.pageSide).contains(shown.width), (1...Limits.pageSide).contains(shown.height)
    else { throw FormReadingError.unusablePage }

    let moved = CGAffineTransform(translationX: -shown.minX, y: -shown.minY)
    let turned: CGAffineTransform
    switch ((page.rotation % 360) + 360) % 360 {
    case 90: turned = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: shown.width)
    case 180: turned = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: shown.width, ty: shown.height)
    case 270: turned = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: shown.height, ty: 0)
    default: turned = .identity
    }
    let onItsSide = page.rotation % 180 != 0
    self.init(
      size: onItsSide ? CGSize(width: shown.height, height: shown.width) : shown.size,
      fromPage: moved.concatenating(turned))
  }

  private init(size: CGSize, fromPage: CGAffineTransform) {
    self.size = size
    self.fromPage = fromPage
    toPage = fromPage.inverted()
  }

  /// The same page with its content turned by `angle` about the middle, to undo a crooked scan.
  func turned(by angle: CGFloat) -> PageSpace {
    let middle = CGPoint(x: size.width / 2, y: size.height / 2)
    let turn = CGAffineTransform(translationX: -middle.x, y: -middle.y)
      .concatenating(CGAffineTransform(rotationAngle: angle))
      .concatenating(CGAffineTransform(translationX: middle.x, y: middle.y))
    return PageSpace(size: size, fromPage: fromPage.concatenating(turn))
  }
}

extension CGRect {
  var middle: CGPoint { CGPoint(x: midX, y: midY) }

  /// How much of this rect's width lies between two edges, from 0 to 1.
  func share(ofWidthIn range: ClosedRange<CGFloat>) -> CGFloat {
    guard width > 0 else { return range.contains(midX) ? 1 : 0 }
    return max(0, min(maxX, range.upperBound) - max(minX, range.lowerBound)) / width
  }

  func overlap(with other: CGRect) -> CGFloat {
    let common = intersection(other)
    return common.isNull ? 0 : common.width * common.height
  }

  var area: CGFloat { width * height }
}

func overlap(_ a: ClosedRange<CGFloat>, _ b: ClosedRange<CGFloat>) -> CGFloat {
  max(0, min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound))
}

extension Collection where Element == CGFloat {
  var median: CGFloat {
    guard !isEmpty else { return 0 }
    let sorted = self.sorted()
    return sorted[sorted.count / 2]
  }
}
