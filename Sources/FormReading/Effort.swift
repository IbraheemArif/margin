import CoreGraphics

/// Adds up how long the system will be busy with a page, before it is asked to draw it or to find its text.
///
/// Neither can be stopped once begun, and a file of a few kilobytes can ask for days of both. So the reader
/// follows the page's own instructions first and counts everything that costs time, and a page that would take
/// too long is turned away. The prices are nanoseconds measured on an M3 Pro, rounded, and rather too high than
/// too low. They only have to tell moments from minutes.
struct Effort {
  private(set) var spent: Double = 0
  /// Pixels for each point when the page is drawn.
  let scale: CGFloat

  var isTooMuch: Bool { spent > Limits.effort }

  init(scale: CGFloat) { self.scale = scale }

  mutating func add(_ nanoseconds: Double) {
    // Products of absurd numbers can be infinite or no number at all. Both mean too much.
    spent = nanoseconds.isFinite ? spent + max(0, nanoseconds) : .infinity
  }

  mutating func addInstruction() { add(1_000) }

  mutating func addNestedDrawing() { add(5_000) }

  func pixels(_ area: CGRect) -> Double { area.isNull ? 0 : Double(area.width * area.height * scale * scale) }

  /// Colouring an area once. See-through colours and round clips are worked out pixel by pixel.
  mutating func addFill(_ area: CGRect, isPlain: Bool) { add(pixels(area) * (isPlain ? 0.006 : 0.16)) }

  /// A layer of its own for a group of drawings.
  mutating func addLayer(_ area: CGRect) { add(pixels(area) * 1.2) }

  mutating func addShading(_ area: CGRect, each: Double) { add(pixels(area) * (2.3 + each)) }

  mutating func addPicture(_ area: CGRect, isPlain: Bool) { add(2_000 + pixels(area) * (isPlain ? 3 : 6)) }

  /// Laying letters out costs more than drawing them, unless they are as large as the page.
  mutating func addLetters(_ count: Int, size: CGFloat, on page: CGRect) {
    let side = Double(min(size, max(page.width, page.height)) * scale)
    add(Double(count) * (6_500 + min(side * side, pixels(page)) * 0.2))
  }

  /// Letters that clip what follows become one outline, which takes longer with every letter in it.
  mutating func addClippingLetters(_ count: Int, after others: Int, size: CGFloat) {
    let (before, now) = (Double(others), Double(others + count))
    add((now * now - before * before) * Double(size * scale) * 0.5)
  }

  struct Stroke {
    var width: CGFloat = 0
    /// One dash and the gap after it. Zero for a line without gaps.
    var period: CGFloat = 0
    var hasRoundEnds = false
    var hasEnds = false
  }

  /// The edges of an outline. Where many curves cross one row of pixels, each is compared with all others.
  mutating func addOutline(_ parts: [DrawnPath.Part], stroke: Stroke? = nil, in clip: CGRect) {
    let count = parts.reduce(0) { $0 + $1.segments.count }
    guard count > 0, clip.height > 0 else { return }
    if let stroke { addDashes(parts, stroke, in: clip) }
    let sides: Double = stroke == nil ? 1 : 2
    let half = min(stroke?.width ?? 0, clip.height) / 2
    let rows = Int(min(20_000, (clip.height * scale).rounded(.up))) + 1
    func place(_ y: CGFloat) -> Double { Double(max(0, min(clip.height, y - clip.minY)) * scale) }

    if count <= 64 {
      var curves = 0.0
      var lines = 0.0
      var low = Double(rows)
      var high = 0.0
      for segment in parts.lazy.flatMap(\.segments) {
        let reach = segment.reach
        let (from, to) = (place(reach.lowerBound - half), place(reach.upperBound + half))
        guard to > from else { continue }
        low = min(low, from)
        high = max(high, to)
        if segment.bends.isEmpty { lines += to - from } else { curves += to - from }
      }
      guard high > low else { return }
      let tall = max(1, high - low)
      let crossing = curves * sides / tall
      add(tall * (300 + crossing * crossing * 10) + lines * 8)
      return
    }
    var curves = [Double](repeating: 0, count: rows + 1)
    var lines = 0.0
    for segment in parts.lazy.flatMap(\.segments) {
      let reach = segment.reach
      let (from, to) = (place(reach.lowerBound - half), place(reach.upperBound + half))
      if segment.bends.isEmpty {
        lines += to - from + 12
      } else if to > from {
        curves[Int(from)] += sides
        curves[min(rows, Int(to) + 1)] -= sides
      }
    }
    var crossing = 0.0
    var sum = 0.0
    for change in curves {
      crossing += change
      sum += 300 + crossing * crossing * 10
    }
    add(sum + lines * 8)
  }

  /// Every dash is an outline of its own. Round ends make it one with curves, and on a wide line they all lie on
  /// top of each other.
  private mutating func addDashes(_ parts: [DrawnPath.Part], _ stroke: Stroke, in clip: CGRect) {
    // Gaps too small to see are left out by the system as well.
    guard stroke.period * scale >= 1 else { return }
    let segments = parts.lazy.flatMap(\.segments)
    let length = segments.reduce(CGFloat(0)) { $0 + $1.length }
    let area = parts.reduce(CGRect.null) { $0.union($1.bounds) }
    let dashes = Double(length / stroke.period)
    let tall = Double(min(clip.height, area.height + stroke.width) * scale)
    let each = Double(min(clip.height, stroke.width + stroke.period / 2) * scale)
    add(dashes * (200 + each * 16))
    // Along a curve, the system measures its length anew for every dash. The longer it is, the closer it looks.
    for segment in segments where !segment.bends.isEmpty {
      add(Double(segment.length / stroke.period) * (segment.length > 20_000 ? 450_000 : 40_000))
    }
    guard stroke.hasEnds, tall > 0 else { return }
    let crossing = dashes * 2 * each / max(tall, each)
    add(max(tall, each) * crossing * crossing * (stroke.hasRoundEnds ? 10 : 1.2))
  }
}
