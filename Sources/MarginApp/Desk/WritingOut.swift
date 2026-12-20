import AppKit
import MarginCore

extension DeskController {
  /// A picture of the mark over the paper, uncovered from its left to its right the way a hand writes.
  public func write(_ mark: Mark, on id: Page.ID, for duration: Double) async {
    guard let page = model.page(id), let paper = pageLayers[id]?.live, let sheet = sheet(of: id),
      let layer = mark.picture(on: page, scale: pixels * sheet.scale.width * magnified)
    else { return }
    let frame = layer.frame
    paper.addSublayer(layer)
    if Glide.reducesMotion {
      Glide.fadeIn(layer)
    } else {
      // With a soft edge, so that it looks like ink and not like a curtain.
      let mask = CAGradientLayer()
      mask.colors = [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)]
      mask.locations = [0, 0.85, 1]
      (mask.startPoint, mask.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
      let whole = frame.width * 1.2
      mask.anchorPoint = CGPoint(x: 0, y: 0)
      mask.bounds = CGRect(x: 0, y: 0, width: whole, height: frame.height)
      mask.position = .zero
      layer.mask = mask
      let move = CABasicAnimation(keyPath: "bounds.size.width")
      (move.fromValue, move.toValue, move.duration) = (0, whole, duration)
      move.timingFunction = CAMediaTimingFunction(controlPoints: 0.35, 0.1, 0.5, 1)
      mask.add(move, forKey: nil)
    }
    try? await Task.sleep(for: .seconds(duration))
    // The mark itself is drawn by then, so that nothing flickers between the two.
    Task {
      try? await Task.sleep(for: .milliseconds(220))
      layer.removeFromSuperlayer()
    }
  }
}

extension Mark {
  /// A picture of it that lies on the paper where it will be, drawn as finely as the page is shown.
  ///
  /// - Parameter scale: How many pixels a point of the page has.
  @MainActor func picture(on page: Page, scale: CGFloat) -> StillLayer? {
    let frame = frame.insetBy(dx: -3, dy: -3)
    let (width, height) = (Int((frame.width * scale).rounded(.up)), Int((frame.height * scale).rounded(.up)))
    guard width > 0, height > 0, width * height < 40_000_000, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -frame.minX, y: -frame.minY)
    draw(in: context)
    let layer = StillLayer()
    layer.contents = context.makeImage()
    layer.zPosition = 9_000
    layer.frame = CGRect(x: frame.minX, y: page.size.height - frame.maxY, width: frame.width, height: frame.height)
    return layer
  }
}
