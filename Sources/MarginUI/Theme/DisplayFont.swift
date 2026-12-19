import AppKit
import CoreText
import SwiftUI

/// Margin Display, the light serif for quiet moments.
public enum DisplayFont {
  static let name = "MarginDisplay-Light"
  static let opticalSizes = 24.0...60.0

  /// True once the font can be used. It is registered for this process only, and never installed on the Mac.
  public static let isRegistered: Bool = {
    guard let url = fileURL else { return false }
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    return NSFont(name: name, size: 12) != nil
  }()

  /// The font at a size, with the letter shapes drawn for that size. Falls back to the system's light serif.
  public static func font(size: CGFloat) -> NSFont {
    let optical = min(max(size, opticalSizes.lowerBound), opticalSizes.upperBound)
    let axis = NSNumber(value: "opsz".utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
    if isRegistered {
      let descriptor = NSFontDescriptor(name: name, size: size).addingAttributes([.variation: [axis: optical]])
      if let font = NSFont(descriptor: descriptor, size: size) { return font }
    }
    let system = NSFont.systemFont(ofSize: size, weight: .light)
    return system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? system
  }

  /// The licence of the font, which lies beside it.
  public static let licence: String? = fileURL.flatMap {
    try? String(
      contentsOf: $0.deletingLastPathComponent().appending(path: "MarginDisplay-OFL.txt"), encoding: .utf8)
  }

  private final class Marker {}

  /// Looks in the app's resources first. The accessor SwiftPM writes is not used: it looks beside `Contents`, where
  /// a signed app may keep nothing, and stops the app when it finds nothing.
  static let fileURL: URL? = {
    let code = Bundle(for: Marker.self)
    let places = [
      Bundle.main.resourceURL, Bundle.main.bundleURL, code.resourceURL, code.bundleURL,
      code.bundleURL.deletingLastPathComponent(), Bundle.main.executableURL?.deletingLastPathComponent(),
    ]
    let files = FileManager.default
    // Build folders are often reached through a link, and a link can't be listed.
    for place in places.compactMap({ $0?.resolvingSymlinksInPath() }) {
      let inside = (try? files.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? []
      let bundles = inside.filter { $0.lastPathComponent.hasSuffix("MarginUI.bundle") }
      let roots = [place] + bundles + bundles.map { $0.appending(path: "Contents/Resources") }
      for root in roots {
        let file = root.appending(path: "Fonts/MarginDisplay.ttf")
        if files.fileExists(atPath: file.path) { return file }
      }
    }
    return nil
  }()
}
