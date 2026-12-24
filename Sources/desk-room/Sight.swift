import AppKit
import Vision

/// What an eye makes of the screen. Everything here is in points of the screen, from its top left.
@MainActor
final class Sight {
  struct Line: Sendable {
    let area: CGRect
    let words: String
    /// Of its letters, in points. How high the line is says little: the Mac finds it in a few steps only.
    let size: CGFloat
    var count: Int { words.split(separator: " ").count }

    init(area: CGRect, words: String) {
      (self.area, self.words) = (area, words)
      let usual = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 12)]).size().width
      size = words.count < 3 ? area.height * 0.8 : min(12 * max(area.width - 2, 1) / max(usual, 1), area.height * 1.2)
    }
  }

  private let visitor: Visitor
  private let screen: CGSize
  /// Words lower than this are only a grey line until somebody looks closely.
  private let smallest: CGFloat
  private nonisolated static let scale: CGFloat = 2

  init(_ visitor: Visitor, screen: CGSize) {
    (self.visitor, self.screen) = (visitor, screen)
    smallest = 11.9 * screen.width / 1440
  }

  /// Seconds that somebody takes to read some words.
  func time(for count: Int) -> Double { Double(count) * 60 / (visitor.reads ?? 240) }

  /// The lines on a picture of the screen, the way the Mac finds text in photos.
  nonisolated static func lines(in picture: CGImage) -> [Line] {
    let ask = VNRecognizeTextRequest()
    ask.recognitionLevel = .accurate
    ask.usesLanguageCorrection = false
    ask.recognitionLanguages = ["en-US"]
    try? VNImageRequestHandler(cgImage: picture).perform([ask])
    let size = CGSize(width: CGFloat(picture.width) / scale, height: CGFloat(picture.height) / scale)
    return (ask.results ?? []).compactMap { found in
      guard let words = found.topCandidates(1).first?.string else { return nil }
      let box = found.boundingBox
      return Line(
        area: CGRect(
          x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width,
          height: box.height * size.height), words: words)
    }
  }

  // MARK: A glance

  /// Shapes, pictures and large words. Small print is a grey line.
  func glance(_ picture: CGImage, _ lines: [Line]) -> CGImage? {
    guard let drawn = Self.canvas(picture.width, picture.height) else { return nil }
    let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
    drawn.draw(picture, in: whole)
    for line in lines where !isRead(line) { cover(line, of: picture, in: drawn) }
    guard let covered = drawn.makeImage() else { return nil }
    return blurred(covered, keeping: visitor.glance ?? 0.27)
  }

  /// Whether a glance is enough for it: a name on a button is, and a line of a text isn't.
  private func isRead(_ line: Line) -> Bool {
    // One letter by itself is often a sign that the Mac takes for one.
    guard line.words.count > 2 else { return true }
    return line.size >= (line.count < 6 ? smallest : smallest * 1.45)
  }

  private func cover(_ line: Line, of picture: CGImage, in context: CGContext) {
    let area = line.area.insetBy(dx: -1, dy: -1).applying(CGAffineTransform(scaleX: Self.scale, y: Self.scale)).integral
    let ink = Self.ink(of: picture, in: area)
    let place = CGRect(
      x: area.minX, y: CGFloat(picture.height) - area.maxY, width: area.width, height: area.height)
    // The emptiest row beside the line is drawn over it, whatever colours that has.
    let rows = [-3, -2, -1, 0, 1].map { area.minY + $0 } + [-1, 0, 1, 2].map { area.maxY + $0 }
    let empty = rows.min { Self.unrest(of: picture, in: area, at: $0) < Self.unrest(of: picture, in: area, at: $1) }
    if let empty,
      let ground = picture.cropping(to: CGRect(x: area.minX, y: max(empty, 0), width: area.width, height: 1))
    {
      context.draw(ground, in: place)
    }
    context.setFillColor(ink.copy(alpha: 0.42) ?? ink)
    context.fill(place.insetBy(dx: 2, dy: area.height * 0.3))
  }

  /// How much changes along one row of pixels.
  private static func unrest(of picture: CGImage, in area: CGRect, at row: CGFloat) -> Int {
    var (sum, last) = (0, -1)
    for column in stride(from: Int(area.minX), to: Int(area.maxX), by: 2) {
      guard let c = picture.colour(x: column, y: Int(row)) else { return .max }
      let light = c.red + c.green + c.blue
      if last >= 0 { sum += abs(light - last) }
      last = light
    }
    return sum
  }

  /// The colour that differs most from the usual one, unless there is next to nothing of it.
  private static func ink(of picture: CGImage, in area: CGRect) -> CGColor {
    var counts: [Int: Int] = [:]
    for column in stride(from: area.minX, to: area.maxX, by: 3) {
      for row in stride(from: area.minY, to: area.maxY, by: 2) {
        guard let c = picture.colour(x: Int(column), y: Int(row)) else { continue }
        let key = (c.red / 8) * 1024 + (c.green / 8) * 32 + c.blue / 8
        counts[key, default: 0] += 1
      }
    }
    func parts(_ key: Int) -> [CGFloat] {
      let all: [Int] = [key / 1024, key / 32 % 32, key % 32]
      return all.map { CGFloat($0 * 8 + 4) / 255 }
    }
    let ground = parts(counts.max { $0.value < $1.value }?.key ?? 0x7FFF)
    func distance(_ key: Int) -> CGFloat {
      let own = parts(key)
      return abs(own[0] - ground[0]) + abs(own[1] - ground[1]) + abs(own[2] - ground[2])
    }
    let enough = counts.values.reduce(0, +) / 40
    let ink = parts(counts.filter { $0.value > enough }.keys.max { distance($0) < distance($1) } ?? 0)
    return CGColor(srgbRed: ink[0], green: ink[1], blue: ink[2], alpha: 1)
  }

  private func blurred(_ picture: CGImage, keeping part: Double) -> CGImage? {
    let (width, height) = (Int(screen.width), Int(screen.height))
    guard let small = Self.canvas(max(Int(Double(width) * part), 1), max(Int(Double(height) * part), 1)),
      let large = Self.canvas(width, height)
    else { return nil }
    small.draw(picture, in: CGRect(x: 0, y: 0, width: small.width, height: small.height))
    guard let less = small.makeImage() else { return nil }
    large.draw(less, in: CGRect(x: 0, y: 0, width: width, height: height))
    return large.makeImage()
  }

  /// Seconds for a glance: until the eye has settled, and for the large words, which nobody can help reading.
  func time(forGlanceAt lines: [Line]) -> Double {
    1.6 + min(time(for: lines.filter { $0.size >= smallest * 1.4 }.reduce(0) { $0 + $1.count }), 6)
  }

  // MARK: Looking closely

  /// The paragraph at a place, or whatever is there if it has no words.
  func paragraph(at place: CGPoint, in lines: [Line]) -> (area: CGRect, words: String) {
    func distance(_ area: CGRect) -> CGFloat {
      hypot(max(area.minX - place.x, 0, place.x - area.maxX), max(area.minY - place.y, 0, place.y - area.maxY))
    }
    let whole = CGRect(origin: .zero, size: screen)
    guard let first = lines.min(by: { distance($0.area) < distance($1.area) }), distance(first.area) < 40 else {
      return (Self.moved(CGRect(x: place.x - 160, y: place.y - 90, width: 320, height: 180), into: whole), "")
    }
    var near = [first]
    var isGrowing = true
    // Nobody reads more than this in one go.
    while isGrowing, near.reduce(0, { $0 + $1.count }) < 90 {
      isGrowing = false
      let all = near.reduce(CGRect.null) { $0.union($1.area) }
      let next = lines.filter { line in !near.contains { $0.area == line.area } }.filter { line in
        let gap = max(line.area.minY - all.maxY, all.minY - line.area.maxY)
        let shared = min(line.area.maxX, all.maxX) - max(line.area.minX, all.minX)
        let isBeside = gap < 0 && max(line.area.minX - all.maxX, all.minX - line.area.maxX) < first.area.height * 1.6
        let isUnder = gap < first.area.height * 0.95 && shared > min(line.area.width, all.width) * 0.4
        return (isBeside || isUnder) && (0.7...1.45).contains(line.size / first.size)
      }.min { distance($0.area) < distance($1.area) }
      if let next {
        near.append(next)
        isGrowing = true
      }
    }
    let area = near.reduce(CGRect.null) { $0.union($1.area) }.insetBy(dx: -14, dy: -10)
    let (width, height) = (max(area.width, 220), max(area.height, 56))
    let room = CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    let words = near.sorted { ($0.area.midY, $0.area.minX) < ($1.area.midY, $1.area.minX) }.map(\.words)
    return (Self.moved(room, into: whole), words.joined(separator: " "))
  }

  private static func moved(_ area: CGRect, into whole: CGRect) -> CGRect {
    let size = CGSize(width: min(area.width, whole.width), height: min(area.height, whole.height))
    return CGRect(
      x: min(max(area.minX, 0), whole.width - size.width), y: min(max(area.minY, 0), whole.height - size.height),
      width: size.width, height: size.height
    ).integral
  }

  func close(_ picture: CGImage, at area: CGRect) -> CGImage? {
    picture.cropping(to: area.applying(CGAffineTransform(scaleX: Self.scale, y: Self.scale)))
  }

  // MARK: What moves

  /// Several moments side by side, as the eye keeps them: smaller, and more blurred than a glance.
  func strip(_ pictures: [CGImage]) -> CGImage? {
    let few = pictures.compactMap { blurred($0, keeping: (visitor.glance ?? 0.27) * 0.6) }
    let size = CGSize(width: (screen.width / 2).rounded(), height: (screen.height / 2).rounded())
    guard !few.isEmpty,
      let context = Self.canvas(Int(size.width + 8) * few.count - 8, Int(size.height))
    else { return nil }
    for (index, one) in few.enumerated() {
      context.draw(one, in: CGRect(origin: CGPoint(x: CGFloat(index) * (size.width + 8), y: 0), size: size))
    }
    return context.makeImage()
  }

  /// Whether two pictures show the same, looked at from far away.
  static func areAlike(_ a: CGImage, _ b: CGImage) -> Bool {
    func few(_ picture: CGImage) -> [UInt8] {
      guard let context = canvas(96, 60) else { return [] }
      context.interpolationQuality = .low
      context.draw(picture, in: CGRect(x: 0, y: 0, width: 96, height: 60))
      return context.makeImage()?.pixels(in: CGRect(x: 0, y: 0, width: 96, height: 60)) ?? []
    }
    return !zip(few(a), few(b)).contains { abs(Int($0) - Int($1)) > 5 }
  }

  static func canvas(_ width: Int, _ height: Int) -> CGContext? {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    context?.interpolationQuality = .high
    return context
  }
}
