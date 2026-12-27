import AppKit
import MarginCore
import MarginUI

/// A glass that follows the pointer and shows what is under it larger, for small print and plans.
@MainActor
final class Lens {
  private static let width: CGFloat = 250
  private static let power: CGFloat = 2.6
  /// How much more than can be seen is drawn at once, so that a small move needs no new picture.
  private static let spare: CGFloat = 1.8

  let layer = CALayer()
  private let glass = CALayer()
  private let picture = CALayer()
  /// What the picture shows, on its page.
  private var shown: (look: Page.Look, marks: [Mark], area: CGRect, scale: CGFloat)?
  private var drawing: Task<Void, Never>?
  /// What is under it now, if that isn't what is being drawn.
  private var asked: (() -> Void)?

  init() {
    let still: [String: any CAAction] = [
      "position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull(), "transform": NSNull(),
      "onOrderIn": NSNull(),
    ]
    for part in [layer, glass, picture] { part.actions = still }
    layer.bounds = CGRect(x: 0, y: 0, width: Self.width, height: Self.width)
    layer.zPosition = 20_000
    layer.shadowColor = Palette.shade.cgColor
    layer.shadowOpacity = 0.5
    layer.shadowRadius = 18
    layer.shadowOffset = CGSize(width: 0, height: 8)
    layer.shadowPath = CGPath(ellipseIn: layer.bounds, transform: nil)
    glass.frame = layer.bounds
    glass.cornerRadius = Self.width / 2
    glass.masksToBounds = true
    glass.backgroundColor = Palette.desk.cgColor
    glass.borderWidth = 2
    glass.borderColor = Palette.sage.cgColor
    glass.addSublayer(picture)
    layer.addSublayer(glass)
  }

  /// What is seen in it, on the page.
  private(set) var area = CGRect.null
  /// Which page that is, and how much larger it is seen than it is.
  private var looksAt: Page.Look?
  private var seenScale: CGFloat = 1

  /// - Parameter middle: Where the pointer is over the desk. The paper can be seen elsewhere than it is laid out.
  func show(_ point: DeskPoint, at middle: CGPoint, pixels: CGFloat) {
    let scale = point.scale * Self.power
    let side = Self.width / scale
    area = CGRect(x: point.point.x - side / 2, y: point.point.y - side / 2, width: side, height: side)
    (looksAt, seenScale) = (point.page.look, scale)
    layer.isHidden = false
    layer.position = middle
    let page = point.page
    let isShown = shown.map {
      $0.look == page.look && $0.marks == page.drawn && $0.scale == scale && $0.area.contains(area)
    }
    place(scale)
    asked = nil
    guard isShown != true else { return }
    // While the paper gets larger under it, every picture of the screen would call off what was asked for by the one
    // before, and nothing were sharp until that is over. So each is drawn to its end, and then the next.
    guard drawing == nil else {
      asked = { [weak self] in self?.show(point, at: middle, pixels: pixels) }
      return
    }
    let wide = area.insetBy(dx: -side * (Self.spare - 1) / 2, dy: -side * (Self.spare - 1) / 2)
    drawing = Task { [weak self] in
      let image = try? await aside(at: .userInitiated) { Self.draw(page, wide, scale: scale * pixels) }
      guard !Task.isCancelled, let self else { return }
      drawing = nil
      if let image, looksAt == page.look {
        shown = (page.look, page.drawn, wide, scale)
        picture.contents = image
        place(seenScale)
      }
      asked?()
    }
  }

  /// Puts the picture where the page is under the middle of the glass. It is flipped like everything on the desk.
  private func place(_ scale: CGFloat) {
    guard let shown else { return }
    picture.frame = CGRect(
      x: (shown.area.minX - area.minX) * scale, y: (area.maxY - shown.area.maxY) * scale,
      width: shown.area.width * scale, height: shown.area.height * scale)
  }

  func hide() {
    layer.isHidden = true
    drawing?.cancel()
    (drawing, asked) = (nil, nil)
  }

  nonisolated private static func draw(_ page: Page, _ area: CGRect, scale: CGFloat) -> CGImage? {
    let side = Int((area.width * scale).rounded())
    guard side > 0, side < 4_000, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -area.minX, y: -area.minY)
    let sheet = CGRect(origin: .zero, size: page.size)
    context.clip(to: sheet)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(sheet)
    page.draw(in: context)
    return context.makeImage()
  }
}

extension DeskController {
  var lensIsOpen: Bool { lens != nil }

  func toggleLens() {
    if let lens {
      lens.layer.removeFromSuperlayer()
      self.lens = nil
      place.hasLens = false
      return
    }
    model.leaveGrid()
    let lens = Lens()
    lens.hide()
    self.lens = lens
    place.hasLens = true
    view.layer?.addSublayer(lens.layer)
    showLens()
  }

  /// Follows the pointer, also when the paper moves under it.
  func showLens() {
    guard let lens else { return }
    guard gesture == nil, let pointed, let point = seenPoint(pointed), point.isOnPage else { return lens.hide() }
    lens.show(point, at: view.convert(pointed.locationInWindow, from: nil), pixels: pixels)
  }
}
