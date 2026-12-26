import AppKit
import DeskKit
import MarginApp
import IOSurface
import QuartzCore

/// What lies where in the window at this moment, as the window server would show it: read from the layers themselves, so
/// that it is the same question for every version of the app, however it moves its things.
@MainActor
struct SeenLayers {
  /// Something that is drawn, in pixels from the top left of the window.
  struct Thing {
    var frame: CGRect
    var strength: CGFloat
    /// The picture in it. Another one means that it was drawn again.
    var picture: ObjectIdentifier
    /// Whether any of it lies in the window, under the bars.
    var isInView = true
  }

  let window: NSWindow
  let desk: DeskController
  let scale: CGFloat
  private let margin: CALayer?

  init(_ window: NSWindow, _ desk: DeskController, scale: CGFloat) {
    (self.window, self.desk, self.scale) = (window, desk, scale)
    margin = desk.scrollView.subviews.first { String(describing: Swift.type(of: $0)).contains("MarginPart") }?.layer
  }

  // MARK: Where a layer is seen

  /// As it is shown now, if anything about it is still moving.
  private static func now(_ layer: CALayer) -> CALayer {
    layer.animationKeys() == nil ? layer : layer.presentation() ?? layer
  }

  /// From the places in a layer to those of the one it lies in.
  private static func up(_ layer: CALayer, in parent: CALayer?) -> CGAffineTransform {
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

  private var whole: CALayer? { window.contentView?.layer }

  /// From the places in a layer to pixels from the top left of the window.
  private func way(from layer: CALayer) -> CGAffineTransform {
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

  // MARK: The paper

  private var pages: CALayer? {
    desk.view.layer?.sublayers?.filter { $0.sublayers?.first?.masksToBounds == true }.max {
      ($0.sublayers?.count ?? 0) < ($1.sublayers?.count ?? 0)
    }
  }

  /// The sheet of paper under a place in the window, or the one that was seen there last.
  func sheet(at place: CGPoint) -> CALayer? {
    guard let pages else { return nil }
    return pages.sublayers?.first { frame(of: $0).contains(place) }
  }

  func frame(of layer: CALayer) -> CGRect { Self.now(layer).bounds.applying(way(from: layer)) }

  /// The pictures of a sheet and everything on it that is drawn, without where they are: they go with the sheet.
  func drawn(on sheet: CALayer) -> Set<ObjectIdentifier> {
    var all: Set<ObjectIdentifier> = []
    func look(_ layer: CALayer) {
      if let picture = layer.contents, !layer.isHidden { all.insert(ObjectIdentifier(picture as AnyObject)) }
      layer.sublayers?.forEach(look)
    }
    look(sheet)
    return all
  }

  /// The washes that say where to write, which lie over the print: where they are as shares of the sheet, their colours
  /// from the top, and how strong they are.
  func washes(on sheet: CALayer) -> [SeenDetail.Wash] {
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

  /// How many pixels the picture of the page has that is seen at a place, for each pixel of the screen that it covers. 1
  /// is a page that was drawn for the size it is seen at.
  func pixels(of sheet: CALayer, at place: CGPoint) -> CGFloat? {
    var found: CGFloat?
    func look(_ layer: CALayer, _ way: CGAffineTransform) {
      guard !layer.isHidden else { return }
      let frame = Self.now(layer).bounds.applying(way)
      if let picture = layer.contents, frame.contains(place), frame.width > 200, frame.height > 200 {
        if let surface = picture as? IOSurface {
          found = CGFloat(surface.width) / frame.width
        } else if CFGetTypeID(picture as CFTypeRef) == CGImage.typeID {
          found = CGFloat(unsafeBitCast(picture as CFTypeRef, to: CGImage.self).width) / frame.width
        }
      }
      // What lies in front comes last.
      for part in (layer.sublayers ?? []).enumerated().sorted(by: {
        ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
      }) {
        look(part.element, Self.up(part.element, in: layer).concatenating(way))
      }
    }
    look(sheet, way(from: sheet))
    return found
  }

  // MARK: Beside the paper

  /// Everything that is drawn in the margin.
  func beside() -> [ObjectIdentifier: Thing] {
    guard let margin, let whole else { return [:] }
    // The paper and the margin begin where the bars end.
    let view = frame(of: desk.scrollView.layer ?? margin).minY...whole.bounds.height * scale
    var things: [ObjectIdentifier: Thing] = [:]
    func look(_ layer: CALayer, _ way: CGAffineTransform, _ strength: CGFloat) {
      let now = Self.now(layer)
      let strength = strength * CGFloat(now.opacity)
      guard !layer.isHidden, strength > 0.004 else { return }
      if let picture = layer.contents {
        let frame = now.bounds.applying(way)
        things[ObjectIdentifier(layer)] = Thing(
          frame: frame, strength: strength, picture: ObjectIdentifier(picture as AnyObject),
          isInView: frame.maxY > view.lowerBound && frame.minY < view.upperBound)
      }
      for part in layer.sublayers ?? [] { look(part, Self.up(part, in: layer).concatenating(way), strength) }
    }
    look(margin, way(from: margin), 1)
    return things
  }

  /// Where what is beside the paper begins, in pixels from the left of the window.
  var marginLeft: CGFloat { margin.map { frame(of: $0).minX } ?? 0 }
}
