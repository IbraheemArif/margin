import AppKit
import DeskKit
import MarginApp
import QuartzCore

/// What changes in the window when the fingers are lifted: the last picture before the desk is laid out, and everything
/// that is seen until 300 ms after that.
///
/// It is asked twice. The layers say what moved, what became paler or stronger and what was exchanged, by name. The
/// pixels say whether anybody can see it.
@MainActor
final class SeenEnd {
  /// The parts of the window that the changes are told apart by.
  enum Part: String, CaseIterable {
    case paper = "the paper", print = "print", answers = "answers and marks", blanks = "blanks", shadows = "shadows"
    case lines = "lines over the paper", notes = "notes", margin = "the margin's head, foot and edge"
    case scrollers = "scroll bars", bar = "the bars", strip = "small pages", others = "something else"
  }

  /// What happened to one part.
  struct Change {
    var part: Part
    /// How many things went somewhere else or have another size, and how far in points.
    var moved = 0
    var way: CGFloat = 0
    /// How many are paler or stronger, and by how much of 1.
    var faded = 0
    var strength: CGFloat = 0
    var exchanged = 0
    var came = 0
    var went = 0
    /// In milliseconds after the lift: when something of it changed first.
    var first: Double

    var isNothing: Bool { moved + faded + exchanged + came + went == 0 }

    var said: String {
      let words = [
        moved > 0 ? "\(moved) moved by up to \(String(format: "%.1f", way)) pt" : nil,
        faded > 0 ? "\(faded) paler or stronger by up to \(Int((strength * 100).rounded()))%" : nil,
        came > 0 ? "\(came) came" : nil, went > 0 ? "\(went) went" : nil,
        exchanged > 0 ? "\(exchanged) drawn anew" : nil,
      ].compactMap { $0 }
      return "\(part.rawValue): \(words.joined(separator: ", ")), first at \(Int(first.rounded())) ms"
    }
  }

  /// How two pictures of the window differ in one place.
  struct Difference {
    var place: String
    /// Of its pixels, how many are clearly others, in per cent.
    var pixels: Double
    /// The same of squares of 16 by 16, by their mean. Print that is only sharper nearly keeps that, and what moved or is
    /// paler doesn't.
    var squares: Double
    /// Of 255, the largest there is.
    var most: Int
    /// How far to the right and down the first picture has to go to be most like the second one, in pixels.
    var shift: (x: Int, y: Int)?

    var said: String {
      let said = String(format: "\(place) %.2f%% of pixels, %.2f%% of squares, at most %d", pixels, squares, most)
      guard let shift, shift != (0, 0) else { return said }
      return said + ", \(shift.x) and \(shift.y) pixels away"
    }
  }

  struct Said {
    /// Whether the desk was laid out at all after the lift, and when, in milliseconds.
    var laidOutAt: Double?
    /// The size in the first picture after that, compared with the last one before, in per cent.
    var size: Double = 0
    var changes: [Change] = []
    /// Between those two pictures, and between the last one before and one 300 ms after the lift.
    var atOnce: [Difference] = []
    var afterwards: [Difference] = []

    /// How far anything went that isn't print, and how much paler or stronger it became.
    var way: CGFloat { changes.filter { $0.part != .print }.map(\.way).max() ?? 0 }
    var strength: CGFloat {
      changes.filter { $0.part != .print }.map { $0.came + $0.went > 0 ? 1 : $0.strength }.max() ?? 0
    }
    var things: Int { changes.filter { $0.part != .print }.reduce(0) { $0 + $1.moved + $1.faded + $1.came + $1.went } }
  }

  private struct Thing {
    var part: Part
    /// Kept, or another one could take its place in memory.
    var layer: CALayer
    var contents: AnyObject?
    var frame: CGRect
    var strength: CGFloat

    var picture: ObjectIdentifier? { contents.map { ObjectIdentifier($0) } }
  }

  private struct Shot {
    var number: Int
    var time: Double
    var window: SeenWindow
    var things: [ObjectIdentifier: Thing]
  }

  var isLaidOut = false
  nonisolated static let long = 300.0

  private let layers: SeenLayers
  private let store = Pixels()
  private var shots = 0
  private var before: Shot?
  private var (after, last): (Shot?, Shot?)
  /// Everything that was seen to change until the end, by its layer.
  private var changed: [ObjectIdentifier: (part: Part, way: CGFloat, strength: CGFloat, kind: Kind, first: Double)] =
    [:]
  private enum Kind { case stayed, exchanged, came, went }
  private var isOver = false
  /// All that was looked at. Layers are told apart by where they lie in memory, so none of them may go.
  private var all: [Shot] = []

  init(_ layers: SeenLayers, _ notes: SeenNotes) { self.layers = layers }

  // MARK: Looking

  /// - Parameter time: In milliseconds after the lift, less than nothing before it.
  func look(at time: Double, _ window: SeenWindow, _ compositor: Compositor) {
    guard !isOver else { return }
    shots += 1
    let shot = Shot(number: shots, time: time, window: window, things: things(window))
    all.append(shot)
    if !isLaidOut {
      if let before { store.drop(before.number) }
      before = shot
      take(shot, compositor)
      return
    }
    guard let before else { return isOver = true }
    compare(before, shot)
    if after == nil {
      after = shot
      take(shot, compositor)
    } else if time >= Self.long {
      last = shot
      take(shot, compositor)
      isOver = true
    }
  }

  private func take(_ shot: Shot, _ compositor: Compositor) {
    compositor.draw(showing: CGRect(x: 0, y: 0, width: 20_000, height: 20_000)) { [store, number = shot.number] in
      store.take($0, number)
    }
  }

  /// Everything that is drawn in the window, by its layer.
  private func things(_ window: SeenWindow) -> [ObjectIdentifier: Thing] {
    guard let whole = layers.whole else { return [:] }
    let (holder, desk) = (layers.holder, layers.desk.view.layer)
    let clear = (window.view.minY + 170 * layers.scale)...(window.view.maxY - 90 * layers.scale)
    var all: [ObjectIdentifier: Thing] = [:]
    func look(_ layer: CALayer, _ way: CGAffineTransform, _ strength: CGFloat, _ part: Part) {
      let now = SeenLayers.now(layer)
      let strength = strength * CGFloat(now.opacity)
      guard !layer.isHidden, strength > 0.004 else { return }
      var part = part
      if let view = layer.delegate as? NSView { part = Self.part(of: view) ?? part }
      if draws(layer) {
        let frame = now.bounds.applying(way)
        var own = part
        if part == .margin, layer.contents != nil, clear.contains(frame.midY), frame.width > 24 { own = .notes }
        if frame.width > 0.5, frame.height > 0.5 {
          all[ObjectIdentifier(layer)] = Thing(
            part: own, layer: layer, contents: layer.contents.map { $0 as AnyObject }, frame: frame,
            strength: strength)
        }
      }
      for child in layer.sublayers ?? [] {
        var next = part
        if layer === desk {
          next = child === holder ? .paper : isShadows(child) ? .shadows : .lines
        } else if layer === holder {
          next = .paper
        } else if part == .paper {
          next =
            SeenLayers.isGroupOfMarks(child)
            ? .answers : child is CAGradientLayer ? .blanks : child.contents != nil ? .print : .paper
          if child.sublayers?.first is CAGradientLayer { next = .blanks }
        }
        look(child, SeenLayers.up(child, in: layer).concatenating(way), strength, next)
      }
    }
    look(whole, layers.way(from: whole), 1, .others)
    return all
  }

  private func isShadows(_ layer: CALayer) -> Bool {
    layer.sublayers?.first.map { $0.contents != nil && $0.contentsCenter.width < 1 } ?? false
  }

  private func draws(_ layer: CALayer) -> Bool {
    layer.contents != nil || layer.borderWidth > 0 || (layer as? CAShapeLayer)?.path != nil
      || (layer as? CAGradientLayer)?.colors != nil || (layer.backgroundColor?.alpha ?? 0) > 0
  }

  private static func part(of view: NSView) -> Part? {
    let name = String(describing: type(of: view))
    if view is NSScroller { return .scrollers }
    if name.contains("MarginPart") || name.contains("Note") { return .margin }
    if name.contains("StripPart") { return .strip }
    if name.contains("BarPart") || name.contains("BarHandle") { return .bar }
    return nil
  }

  private func compare(_ before: Shot, _ now: Shot) {
    let (scale, view) = (layers.scale, CGRect(x: 0, y: 0, width: 1e6, height: now.window.view.maxY))
    func note(_ id: ObjectIdentifier, _ part: Part, _ way: CGFloat, _ strength: CGFloat, _ kind: Kind) {
      var one = changed[id] ?? (part, 0, 0, kind, now.time)
      (one.way, one.strength) = (max(one.way, way), max(one.strength, strength))
      if kind != .stayed { one.kind = kind }
      changed[id] = one
    }
    for (id, thing) in now.things {
      guard let old = before.things[id] else {
        if thing.frame.intersects(view), thing.strength > 0.02 { note(id, thing.part, 0, thing.strength, .came) }
        continue
      }
      guard thing.frame.intersects(view) || old.frame.intersects(view) else { continue }
      // SwiftUI takes a layer that is over for another text. That one went, and this one came.
      if thing.picture != old.picture, thing.frame.size != old.frame.size, thing.part == .notes || thing.part == .margin
      {
        note(id, thing.part, 0, max(thing.strength, old.strength), .came)
        continue
      }
      let (a, b) = (old.frame, thing.frame)
      let way = max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY)) / scale
      let strength = abs(thing.strength - old.strength)
      let isExchanged = thing.picture != old.picture
      if way > 0.5 || strength > 0.02 || isExchanged {
        note(id, thing.part, way > 0.5 ? way : 0, strength > 0.02 ? strength : 0, isExchanged ? .exchanged : .stayed)
      }
    }
    for (id, old) in before.things where now.things[id] == nil && old.frame.intersects(view) && old.strength > 0.02 {
      note(id, old.part, 0, old.strength, .went)
    }
  }

  // MARK: Saying it

  func said() -> Said {
    var said = Said()
    guard let before, let after else { return said }
    said.laidOutAt = after.time
    if let a = before.window.sheets.first, let b = after.window.sheets.first(where: { $0.page == a.page }) {
      said.size = Double(b.frame.width / a.frame.width - 1) * 100
    }
    for part in Part.allCases {
      let ones = changed.values.filter { $0.part == part }
      var change = Change(part: part, first: ones.map(\.first).min() ?? 0)
      change.moved = ones.count { $0.way > 0 }
      change.way = ones.map(\.way).max() ?? 0
      change.faded = ones.count { $0.strength > 0 && ($0.kind == .stayed || $0.kind == .exchanged) }
      change.strength = ones.map(\.strength).max() ?? 0
      change.exchanged = ones.count { $0.kind == .exchanged }
      change.came = ones.count { $0.kind == .came }
      change.went = ones.count { $0.kind == .went }
      if !change.isNothing { said.changes.append(change) }
    }
    said.atOnce = differences(before, after)
    if let last { said.afterwards = differences(before, last) }
    return said
  }

  private func differences(_ a: Shot, _ b: Shot) -> [Difference] {
    guard let one = store.pixels(a.number), let other = store.pixels(b.number), one.width == other.width else {
      return []
    }
    let view = a.window.view
    let paper = a.window.sheets.map { $0.frame.intersection(view) }.filter { !$0.isNull }
    let left = min(a.window.marginLeft + 16 * layers.scale, b.window.marginLeft + 16 * layers.scale)
    // Each square belongs to one part of the window.
    let side = 16
    func place(_ x: Int, _ y: Int) -> Int {
      let point = CGPoint(x: x + side / 2, y: y + side / 2)
      if point.y < view.minY { return 0 }
      if point.x < view.minX { return 1 }
      if !layers.isBare, point.x >= left { return 2 }
      return paper.contains { $0.contains(point) } ? 3 : 4
    }
    let names = ["bars", "small pages", "margin", "paper", "desk"]
    var (squares, pixels) = ([Int](repeating: 0, count: 5), [Int](repeating: 0, count: 5))
    var (otherSquares, otherPixels) = (squares, pixels)
    var most = squares
    one.data.withUnsafeBytes { first in
      other.data.withUnsafeBytes { second in
        for y in stride(from: 0, to: one.height - side + 1, by: side) {
          for x in stride(from: 0, to: one.width - side + 1, by: side) {
            let part = place(x, y)
            var (sum, count, top) = (0, 0, 0)
            for row in y..<(y + side) {
              let start = (row * one.width + x) * 4
              for pixel in stride(from: start, to: start + side * 4, by: 4) {
                var largest = 0
                for colour in 0..<3 {
                  let step = Int(second[pixel + colour]) - Int(first[pixel + colour])
                  sum += step
                  largest = max(largest, abs(step))
                }
                if largest > 8 { count += 1 }
                top = max(top, largest)
              }
            }
            squares[part] += 1
            pixels[part] += side * side
            otherPixels[part] += count
            if abs(sum) > 4 * side * side * 3 { otherSquares[part] += 1 }
            most[part] = max(most[part], top)
          }
        }
      }
    }
    return names.indices.filter { squares[$0] > 0 && most[$0] > 8 }.map { part in
      Difference(
        place: names[part], pixels: Double(otherPixels[part]) / Double(pixels[part]) * 100,
        squares: Double(otherSquares[part]) / Double(squares[part]) * 100, most: most[part],
        shift: part == 3 ? paper.max { $0.width * $0.height < $1.width * $1.height }.map { shift(one, other, $0) } : nil
      )
    }
  }

  /// How far a part of the first picture has to go to be most like the second one. Nobody would see that from the frames
  /// of the layers alone, because the print can lie elsewhere in its picture.
  private func shift(_ one: Pixels.Picture, _ other: Pixels.Picture, _ part: CGRect) -> (x: Int, y: Int) {
    let most = 4
    let area = part.insetBy(dx: 12, dy: 12).intersection(CGRect(x: 0, y: 0, width: one.width, height: one.height))
      .integral
    guard area.width > 50, area.height > 50 else { return (0, 0) }
    let ways = (-most...most).flatMap { y in (-most...most).map { (x: $0, y: y) } }
    return one.data.withUnsafeBytes { first in
      other.data.withUnsafeBytes { second in
        func off(_ way: (x: Int, y: Int)) -> Int {
          var sum = 0
          for y in stride(from: Int(area.minY), to: Int(area.maxY), by: 3) {
            let (from, to) = (y * one.width * 4 + 1, (y + way.y) * one.width * 4 + 1)
            for x in stride(from: Int(area.minX), to: Int(area.maxX), by: 3) {
              sum += abs(Int(second[to + (x + way.x) * 4]) - Int(first[from + x * 4]))
            }
          }
          return sum
        }
        let still = off((0, 0))
        let best = ways.map { (way: $0, off: off($0)) }.min { $0.off < $1.off }
        return best.flatMap { $0.off < still ? $0.way : nil } ?? (0, 0)
      }
    }
  }
}

/// Whole pictures of the window as the graphics card brought them.
private final class Pixels: @unchecked Sendable {
  struct Picture {
    var data: Data
    var width: Int
    var height: Int
  }

  private let lock = NSLock()
  private var pictures: [Int: Picture] = [:]
  private var dropped: Set<Int> = []

  func take(_ sight: Sight, _ number: Int) {
    guard !lock.withLock({ dropped.contains(number) }) else { return }
    var data = Data(capacity: sight.width * sight.height * 4)
    for row in 0..<sight.height { data.append(sight.row(row), count: sight.width * 4) }
    lock.withLock {
      if !dropped.contains(number) { pictures[number] = Picture(data: data, width: sight.width, height: sight.height) }
    }
  }

  func drop(_ number: Int) {
    lock.withLock {
      pictures[number] = nil
      dropped.insert(number)
    }
  }

  func pixels(_ number: Int) -> Picture? { lock.withLock { pictures[number] } }
}
