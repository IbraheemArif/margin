import AppKit
import DeskKit
import IOSurface
import MarginApp
import QuartzCore

/// What lies where in the window at one moment, in pixels from its top left.
struct SeenWindow {
  /// Something that is drawn beside the paper.
  struct Thing {
    var frame: CGRect
    var strength: CGFloat
    /// The picture in it. Another one means that it was drawn again.
    var picture: ObjectIdentifier
    /// Whether any of it lies in the window, under the bars.
    var isInView = true
  }

  /// One picture of the print, and how many pixels it has for each pixel of the screen that it covers.
  struct Picture {
    var frame: CGRect
    var pixels: CGFloat
    var strength: CGFloat
  }

  struct Sheet {
    /// Counted from 0.
    var page: Int
    var frame: CGRect
    /// Those of the print, from the back to the front.
    var print: [Picture] = []
    /// The same of the answers and marks that are in view.
    var answers: [Picture] = []
    /// Everything on it that is drawn, print and answers apart.
    var drawn: (print: Set<ObjectIdentifier>, answers: Set<ObjectIdentifier>) = ([], [])
  }

  var sheets: [Sheet] = []
  var beside: [ObjectIdentifier: Thing] = [:]
  /// Where what is beside the paper begins, from the left of the window.
  var marginLeft: CGFloat = 0
  /// The part of the window that shows the desk.
  var view = CGRect.zero

  /// The sheet that lies under a place, or the one next to it.
  func sheet(at place: CGPoint) -> Sheet? {
    sheets.min { Self.way(from: place, to: $0.frame) < Self.way(from: place, to: $1.frame) }
  }

  private static func way(from place: CGPoint, to frame: CGRect) -> CGFloat {
    hypot(
      max(frame.minX - place.x, place.x - frame.maxX, 0), max(frame.minY - place.y, place.y - frame.maxY, 0))
  }

  // MARK: How sharp

  /// Of the pixels that a page needs, how many its picture has: where it has the fewest, and all over it. 1 is a page that
  /// was drawn for the size it is seen at. It is asked at 25 places, spread over what is seen of the page.
  ///
  /// - Parameter most: How many pixels there are across all of the page. Nobody can draw more of a scan than it has.
  func pixels(of sheet: Sheet, most: CGFloat?) -> (least: CGFloat, all: CGFloat)? {
    let seen = sheet.frame.intersection(view)
    guard !seen.isNull, seen.width > 1, seen.height > 1 else { return nil }
    let needed = min((most ?? .infinity) / sheet.frame.width, 1)
    var (least, sum) = (CGFloat.infinity, CGFloat(0))
    for row in 0..<5 {
      for column in 0..<5 {
        let place = CGPoint(
          x: seen.minX + seen.width * (CGFloat(column) + 0.5) / 5, y: seen.minY + seen.height * (CGFloat(row) + 0.5) / 5
        )
        var has: CGFloat = 0
        for picture in sheet.print where picture.frame.contains(place) {
          has += (picture.pixels - has) * picture.strength
        }
        let share = min(has / needed, 1)
        least = min(least, share)
        sum += share
      }
    }
    return (least, sum / 25)
  }

  /// How much of the desk a sheet takes up.
  func share(of sheet: Sheet) -> CGFloat {
    let seen = sheet.frame.intersection(view)
    return seen.isNull ? 0 : seen.width * seen.height / max(view.width * view.height, 1)
  }
}

/// What lies where in the window at this moment, as the window server would show it: read from the layers themselves, so
/// that it is the same question for every version of the app, however it moves its things.
@MainActor
final class SeenLayers {
  let window: NSWindow
  let desk: DeskController
  let scale: CGFloat
  private let margins: [CALayer]
  /// The layers and pictures of the last look. They are told apart by where they lie in memory, and that of one that is
  /// gone would be given to the next.
  private var held: [AnyObject] = []
  /// Which page lies where on the desk, as it is laid out.
  private var pages: (layout: DeskLayout, places: [Place: Int])?

  private struct Place: Hashable {
    let (x, y): (Int, Int)
    init(_ point: CGPoint) { (x, y) = (Int((point.x * 4).rounded()), Int((point.y * 4).rounded())) }
  }

  init(_ window: NSWindow, _ desk: DeskController, scale: CGFloat) {
    (self.window, self.desk, self.scale) = (window, desk, scale)
    // Whatever stands for the margin: its own view, and any that would show its notes in its stead.
    margins = desk.scrollView.subviews.filter {
      let name = String(describing: Swift.type(of: $0))
      return name.contains("Margin") || name.contains("Note")
    }.compactMap(\.layer)
  }

  // MARK: Where a layer is seen

  /// As it is shown now, if anything about it is still moving.
  static func now(_ layer: CALayer) -> CALayer {
    layer.animationKeys() == nil ? layer : layer.presentation() ?? layer
  }

  /// From the places in a layer to those of the one it lies in.
  static func up(_ layer: CALayer, in parent: CALayer?) -> CGAffineTransform {
    let (now, bounds) = (now(layer), now(layer).bounds)
    let anchor = CGPoint(
      x: bounds.minX + now.anchorPoint.x * bounds.width, y: bounds.minY + now.anchorPoint.y * bounds.height)
    var way = CGAffineTransform(translationX: -anchor.x, y: -anchor.y)
      .concatenating(now.affineTransform())
      .concatenating(CGAffineTransform(translationX: now.position.x, y: now.position.y))
    if let parent, parent.isGeometryFlipped {
      let around = Self.now(parent).bounds
      way = way.concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: around.minY * 2 + around.height))
    }
    return way
  }

  var whole: CALayer? { window.contentView?.layer }

  /// From the places in a layer to pixels from the top left of the window.
  func way(from layer: CALayer) -> CGAffineTransform {
    guard let whole else { return .identity }
    var way = CGAffineTransform.identity
    var next: CALayer? = layer
    while let here = next, here !== whole {
      way = way.concatenating(Self.up(here, in: here.superlayer))
      next = here.superlayer
    }
    return way.concatenating(
      CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: whole.bounds.height * scale))
  }

  func frame(of layer: CALayer) -> CGRect { Self.now(layer).bounds.applying(way(from: layer)) }

  // MARK: All of it

  func read() -> SeenWindow {
    var seen = SeenWindow()
    let before = held
    defer { withExtendedLifetime(before) {} }
    held = []
    // Not the layer that is scrolled, which is as large as all pages.
    seen.view = desk.scrollView.contentView.layer.map(frame) ?? .zero
    if let whole {
      seen.view = seen.view.intersection(CGRect(x: 0, y: 0, width: 1e6, height: whole.bounds.height * scale))
    }
    if let holder {
      let way = way(from: holder)
      for sheet in holder.sublayers ?? [] {
        if let read = read(sheet, Self.up(sheet, in: holder).concatenating(way), in: seen.view) {
          seen.sheets.append(read)
        }
      }
    }
    for margin in margins {
      read(margin, way(from: margin), 1, seen.view, &seen.beside)
      seen.marginLeft = max(seen.marginLeft, frame(of: margin).minX)
    }
    return seen
  }

  // MARK: The paper

  /// The layer that all pages lie in.
  var holder: CALayer? {
    desk.view.layer?.sublayers?.filter { $0.sublayers?.first?.masksToBounds == true }.max {
      ($0.sublayers?.count ?? 0) < ($1.sublayers?.count ?? 0)
    }
  }

  private func page(of sheet: CALayer) -> Int? {
    let layout = desk.currentLayout
    if pages?.layout != layout {
      pages = (
        layout,
        Dictionary(
          layout.sheets.enumerated().map { (Place(CGPoint(x: $1.frame.midX, y: $1.frame.midY)), $0) },
          uniquingKeysWith: { first, _ in first })
      )
    }
    return pages?.places[Place(sheet.position)]
  }

  private func read(_ sheet: CALayer, _ way: CGAffineTransform, in view: CGRect) -> SeenWindow.Sheet? {
    guard let page = page(of: sheet) else { return nil }
    var read = SeenWindow.Sheet(page: page, frame: Self.now(sheet).bounds.applying(way))
    let isSeen = read.frame.intersects(view)
    func look(_ layer: CALayer, _ way: CGAffineTransform, _ strength: CGFloat, isMark: Bool) {
      guard !layer.isHidden else { return }
      // Marks lie in groups that let them reach the print, and nothing else does.
      let isGroup = Self.isGroupOfMarks(layer)
      let isMark = isMark || isGroup
      let strength = strength * CGFloat(Self.now(layer).opacity)
      if let picture = layer.contents, strength > 0.004 {
        let id = ObjectIdentifier(picture as AnyObject)
        held.append(picture as AnyObject)
        if isMark { read.drawn.answers.insert(id) } else { read.drawn.print.insert(id) }
        let frame = Self.now(layer).bounds.applying(way)
        if isSeen, let width = Self.width(of: picture), frame.width > 2 {
          let one = SeenWindow.Picture(frame: frame, pixels: width / frame.width, strength: strength)
          if isMark {
            if frame.intersects(view) { read.answers.append(one) }
          } else {
            read.print.append(one)
          }
        }
      }
      guard let parts = layer.sublayers else { return }
      // What lies in front comes last.
      let isSorted = zip(parts, parts.dropFirst()).allSatisfy { $0.zPosition <= $1.zPosition }
      let order =
        isSorted
        ? parts
        : parts.enumerated().sorted {
          ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
        }.map(\.element)
      for part in order { look(part, Self.up(part, in: layer).concatenating(way), strength, isMark: isMark) }
    }
    look(sheet, way, 1, isMark: false)
    return read
  }

  static func isGroupOfMarks(_ layer: CALayer) -> Bool { layer is CATransformLayer }

  private static func width(of picture: Any) -> CGFloat? {
    if let surface = picture as? IOSurface { return CGFloat(surface.width) }
    guard CFGetTypeID(picture as CFTypeRef) == CGImage.typeID else { return nil }
    return CGFloat(unsafeBitCast(picture as CFTypeRef, to: CGImage.self).width)
  }

  /// The washes that say where to write, which lie over the print: where they are as shares of the sheet, their colours
  /// from the top, and how strong they are.
  func washes(at place: CGPoint) -> [SeenDetail.Wash] {
    guard let sheet = holder?.sublayers?.first(where: { frame(of: $0).contains(place) }) else { return [] }
    let (whole, start) = (frame(of: sheet), way(from: sheet))
    var all: [SeenDetail.Wash] = []
    func look(_ layer: CALayer, _ way: CGAffineTransform) {
      guard !layer.isHidden else { return }
      if let layer = layer as? CAGradientLayer, let colours = layer.colors {
        let frame = layer.bounds.applying(way)
        let place = CGRect(
          x: (frame.minX - whole.minX) / whole.width, y: (frame.minY - whole.minY) / whole.height,
          width: frame.width / whole.width, height: frame.height / whole.height)
        all.append(SeenDetail.Wash(place: place, colours: colours as CFArray, strength: CGFloat(layer.opacity)))
      }
      for part in layer.sublayers ?? [] { look(part, Self.up(part, in: layer).concatenating(way)) }
    }
    look(sheet, start)
    return all
  }

  // MARK: Beside the paper

  /// Whether there is no margin.
  var isBare: Bool { margins.allSatisfy(\.isHidden) }

  /// The ground that each note has to itself: as wide as nearly all of the margin, and half a gap higher and lower than
  /// the note.
  func grounds() -> [CGRect] {
    var all: [CGRect] = []
    for margin in margins {
      let width = frame(of: margin).width * 0.7
      func look(_ layer: CALayer, _ way: CGAffineTransform) {
        let frame = Self.now(layer).bounds.applying(way)
        if layer.contents == nil, frame.width > width, (24 * scale...140 * scale).contains(frame.height) {
          all.append(frame)
        }
        for part in layer.sublayers ?? [] { look(part, Self.up(part, in: layer).concatenating(way)) }
      }
      look(margin, way(from: margin))
    }
    return all
  }

  private func read(
    _ layer: CALayer, _ way: CGAffineTransform, _ strength: CGFloat, _ view: CGRect,
    _ things: inout [ObjectIdentifier: SeenWindow.Thing]
  ) {
    let now = Self.now(layer)
    let strength = strength * CGFloat(now.opacity)
    guard !layer.isHidden, strength > 0.004 else { return }
    if let picture = layer.contents {
      let frame = now.bounds.applying(way)
      held += [layer, picture as AnyObject]
      things[ObjectIdentifier(layer)] = SeenWindow.Thing(
        frame: frame, strength: strength, picture: ObjectIdentifier(picture as AnyObject),
        isInView: frame.maxY > view.minY && frame.minY < view.maxY)
    }
    for part in layer.sublayers ?? [] {
      read(part, Self.up(part, in: layer).concatenating(way), strength, view, &things)
    }
  }
}
