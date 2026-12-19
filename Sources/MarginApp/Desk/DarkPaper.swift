import AppKit
import CoreImage

/// Light words on dark paper, for reading at night. It is only how the screen shows the pages. The marks keep their
/// colours, and a copy or a print knows nothing about it.
enum DarkPaper {
  private static let key = "DarkPaper"

  @MainActor static var isOn: Bool {
    get { UserDefaults.standard.bool(forKey: key) }
    set { UserDefaults.standard.set(newValue, forKey: key) }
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
}

extension DeskController {
  /// Shows all pages the way that was chosen, and those that come later as well.
  func showPaper() {
    let filters = DarkPaper.isOn ? DarkPaper.filters() : []
    for layer in pageLayers.values { layer.paper.filters = filters }
    typing.show(filters)
  }
}
