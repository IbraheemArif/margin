import AppKit
import MarginCore
import MarginUI

/// What lies over the paper and isn't on it: the frame round a selected mark with its handles, the
/// words that are selected or were found, and the selection and caret of text being typed. It is
/// measured on the desk, so it stays as fine as it is however large the page is shown.
@MainActor
final class DeskOverlay {
  private let found = StillLayer()
  private let words = StillLayer()
  private let selection = StillLayer()
  private let frame = CAShapeLayer()
  private let handles = CAShapeLayer()
  private let caret = StillLayer()
  private let composing = CAShapeLayer()
  private let drop = StillLayer()
  private(set) var caretFrame: CGRect?
  /// Colours the paper and leaves the letters as dark as they are.
  private static let ink = "multiplyBlendMode"

  init(in host: CALayer) {
    let none: [String: any CAAction] = [
      "path": NSNull(), "hidden": NSNull(), "onOrderIn": NSNull(), "position": NSNull(),
    ]
    for line in [frame, handles, composing] {
      line.actions = none
      line.fillColor = nil
      line.strokeColor = Palette.find.cgColor
    }
    frame.lineWidth = 1
    frame.opacity = 0.75
    handles.lineWidth = 1.5
    handles.fillColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    composing.lineWidth = 1
    caret.backgroundColor = Palette.find.cgColor
    caret.isHidden = true
    drop.backgroundColor = Palette.sage.cgColor
    drop.cornerRadius = 1.5
    drop.isHidden = true
    for layer in [found, words, selection, frame, handles, composing, caret, drop] {
      host.addSublayer(layer)
    }
  }

  func update(_ desk: DeskController) {
    showSelectedMarks(desk)
    showSelectedWords(desk)
    showFound(desk)
  }

  // MARK: The selected marks

  private func showSelectedMarks(_ desk: DeskController) {
    if desk.model.selectedMarks.count > 1 { return showSeveral(desk) }
    guard let (page, mark) = desk.model.selected, let sheet = desk.sheet(of: page.id) else {
      frame.isHidden = true
      handles.isHidden = true
      return
    }
    frame.isHidden = false
    handles.isHidden = false
    let isLine =
      switch mark.kind {
      case .line, .arrow, .highlight: true
      default: false
      }
    // These are held at their ends, and a box round them would only be in the way.
    frame.path =
      isLine
      ? nil : CGPath(rect: sheet.onDesk(mark.frame).insetBy(dx: -3.5, dy: -3.5), transform: nil)
    let dots = CGMutablePath()
    for (handle, place) in mark.handles {
      var point = sheet.onDesk(place)
      if !isLine {
        point = Self.outside(point, handle, by: 3.5 - mark.lineInset * sheet.scale.width)
      }
      dots.addEllipse(in: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
    }
    handles.path = dots
  }

  /// Only a frame round each. They can be moved together, but not be resized.
  private func showSeveral(_ desk: DeskController) {
    let frames = CGMutablePath()
    for (page, mark) in desk.model.pickedMarks {
      guard let sheet = desk.sheet(of: page.id) else { continue }
      frames.addRect(sheet.onDesk(mark.frame).insetBy(dx: -3.5, dy: -3.5))
    }
    frame.path = frames
    frame.isHidden = false
    handles.isHidden = true
  }

  /// Handles sit on the frame, which lies a little outside the mark.
  private static func outside(_ point: CGPoint, _ handle: Mark.Handle, by distance: CGFloat)
    -> CGPoint
  {
    let left = [.bottomLeft, .left, .topLeft].contains(handle)
    let right = [.bottomRight, .right, .topRight].contains(handle)
    let top = [.topLeft, .top, .topRight].contains(handle)
    let bottom = [.bottomLeft, .bottom, .bottomRight].contains(handle)
    return CGPoint(
      x: point.x + (left ? -distance : right ? distance : 0),
      y: point.y + (top ? -distance : bottom ? distance : 0))
  }

  // MARK: Selected words

  private func showSelectedWords(_ desk: DeskController) {
    words.sublayers?.forEach { $0.removeFromSuperlayer() }
    for (page, letters) in desk.model.selectedLetters {
      guard desk.pageLayers[page.id] != nil, let sheet = desk.sheet(of: page.id),
        let text = desk.model.texts.text(on: page)
      else { continue }
      for area in text.areas(of: letters, except: page.blackAreas) {
        add(sheet.onDesk(area), to: words)
      }
    }
  }

  private func add(_ area: CGRect, to layer: CALayer) {
    let chosen = StillLayer()
    chosen.frame = area
    chosen.backgroundColor = Palette.find.opacity(0.24).cgColor
    chosen.compositingFilter = Self.ink
    layer.addSublayer(chosen)
  }

  // MARK: What was found

  private func showFound(_ desk: DeskController) {
    found.sublayers?.forEach { $0.removeFromSuperlayer() }
    guard desk.model.find.isOpen else { return }
    let current = desk.model.currentFound
    // There can be thousands. Only those near the window are drawn.
    let near = desk.visible.insetBy(dx: 0, dy: -desk.viewport.height)
    for place in desk.model.foundPlaces {
      guard let sheet = desk.sheet(of: place.page), sheet.frame.intersects(near) else { continue }
      for area in place.areas {
        let layer = StillLayer()
        layer.frame = sheet.onDesk(area).insetBy(dx: -2, dy: -1)
        layer.cornerRadius = 2
        layer.backgroundColor =
          place == current
          ? Palette.found.opacity(0.34).cgColor : Palette.found.opacity(0.22).cgColor
        if place == current {
          layer.borderWidth = 1.5
          layer.borderColor = Palette.find.cgColor
        }
        layer.compositingFilter = Self.ink
        found.addSublayer(layer)
      }
    }
  }

  // MARK: Files from outside

  /// A line across the paper where they will go.
  func showDrop(at line: CGRect?) {
    drop.isHidden = line == nil
    if let line { drop.frame = line }
  }

  var dropLine: CGRect? { drop.isHidden ? nil : drop.frame }

  // MARK: Typing

  /// - Parameters:
  ///   - caret: Nil while words are selected, or while nothing is typed.
  ///   - marked: Words an input method is still working on.
  func showTyping(caret place: CGRect?, selected: [CGRect], marked: [CGRect]) {
    selection.sublayers?.forEach { $0.removeFromSuperlayer() }
    for area in selected { add(area, to: selection) }
    let lines = CGMutablePath()
    for area in marked {
      lines.addLines(
        between: [
          CGPoint(x: area.minX, y: area.maxY + 0.5), CGPoint(x: area.maxX - 1, y: area.maxY + 0.5),
        ])
    }
    composing.path = lines
    caretFrame = place
    guard let place else {
      caret.isHidden = true
      caret.removeAnimation(forKey: "blink")
      return
    }
    caret.isHidden = false
    caret.frame = place
    blink()
  }

  /// Solid while typing, and then on and off as everywhere on a Mac.
  private func blink() {
    caret.removeAnimation(forKey: "blink")
    guard !Glide.reducesMotion else { return }
    let blink = CAKeyframeAnimation(keyPath: "opacity")
    blink.values = [1, 1, 0]
    blink.keyTimes = [0, 0.5, 1]
    blink.calculationMode = .discrete
    blink.duration = 1.06
    blink.repeatCount = .infinity
    blink.beginTime = CACurrentMediaTime() + 0.1
    caret.add(blink, forKey: "blink")
  }
}

extension Mark {
  /// Handles of a drawn line lie on its middle, and its frame on its edge.
  fileprivate var lineInset: CGFloat {
    switch kind {
    case .pen, .highlighter: -width / 2
    default: 0
    }
  }
}

extension Palette {
  /// Words that were looked for, on white paper.
  static let found = Tint(0x7FC49B)
}
