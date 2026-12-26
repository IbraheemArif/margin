import AppKit
import CoreImage

/// Light words on dark paper, for reading at night. It is only how the screen shows the pages. The marks keep their
/// colours, and a copy or a print knows nothing about it.
enum DarkPaper {
  private static let key = "DarkPaper"

  @MainActor static var isOn: Bool {
    get { Settled.store.bool(forKey: key) }
    set { Settled.store.set(newValue, forKey: key) }
  }

  /// Core Image counts light and not what a screen calls it, so the dark green of the paper is a very small number.
  ///
  /// Dark for light and light for dark, with every colour as it was, and nothing as hard as black and white.
  static func filters() -> [CIFilter] {
    let turned = [
      CIFilter(name: "CIColorInvert"), CIFilter(name: "CIHueAdjust", parameters: [kCIInputAngleKey: Double.pi]),
      CIFilter(
        name: "CIColorMatrix",
        parameters: [
          "inputRVector": CIVector(x: 0.80, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.80, z: 0, w: 0),
          "inputBVector": CIVector(x: 0, y: 0, z: 0.78, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
          "inputBiasVector": CIVector(x: 0.0105, y: 0.018, z: 0.0139, w: 0),
        ]),
    ]
    return turned.compactMap { $0 }
  }

  private static let drawing = CIContext()

  /// The same for a small picture, which is shown by itself. As it is if the Mac can't do it.
  static func dark(_ picture: CGImage) -> CGImage {
    let image = filters().reduce(CIImage(cgImage: picture)) { image, filter in
      filter.setValue(image, forKey: kCIInputImageKey)
      return filter.outputImage ?? image
    }
    return drawing.createCGImage(image, from: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
      ?? picture
  }
}

extension CALayer {
  private static let ink = "ink"

  /// Colours the paper under it and leaves the letters as dark as they are, as the same mark does in the copy. On dark
  /// paper it lies over the letters, which are the light ones there.
  @MainActor func liesLikeInk() {
    name = Self.ink
    compositingFilter = DarkPaper.isOn ? nil : "multiplyBlendMode"
  }

  /// The paper under them has become dark or light.
  @MainActor fileprivate func inkFollowsPaper() {
    if name == Self.ink { liesLikeInk() }
    sublayers?.forEach { $0.inkFollowsPaper() }
  }
}

extension DeskController {
  /// Shows all pages the way that was chosen, and those that come later as well.
  func showPaper() {
    let filters = DarkPaper.isOn ? DarkPaper.filters() : []
    for layer in pageLayers.values {
      layer.paper.filters = filters
      Glide.still { layer.paper.inkFollowsPaper() }
    }
    typing.show(filters)
    pictures.isDark = DarkPaper.isOn
  }
}
