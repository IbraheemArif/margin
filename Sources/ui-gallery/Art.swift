import AppKit
import MarginUI
import SwiftUI

/// The made-up documents from the design, read from its folder and never put in the app.
@MainActor
final class Art {
  private let folder: URL
  let name: CGPath
  let keys: CGPath

  init(folder: URL) throws {
    self.folder = folder
    let script = try String(contentsOf: folder.appending(path: "strokes.js"), encoding: .utf8)
    func path(_ name: String) throws -> CGPath {
      let parts = script.components(separatedBy: "\(name)=\"")
      guard parts.count > 1, let text = parts[1].components(separatedBy: "\"").first, let path = PathData.path(text)
      else { throw SnapshotError.noPicture(name) }
      return path
    }
    self.name = try path("NORA")
    keys = try path("KEYS")
  }

  /// - Parameter width: In pixels. The app draws its small pages at the size they are shown, so the gallery does too.
  func picture(_ name: String, width: Int = 1836) throws -> Image {
    let url = folder.appending(path: "\(name).webp")
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: width * 792 / 612,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = name == "form"
        ? CGImageSourceCreateImageAtIndex(source, 0, nil)
        : CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw SnapshotError.noPicture(name) }
    return Snapshot.picture(image)
  }

  /// The signature of the drawing as strokes: the middle of each line and how wide it is there. The drawing only has
  /// its outline.
  func nameStrokes() -> [InkStroke] {
    let scale = 450.0 / 152
    let fine = 5.0
    var place = CGAffineTransform(translationX: 92, y: 34).scaledBy(x: scale, y: scale)
      .translatedBy(x: -326, y: -580)
    guard let outline = name.copy(using: &place) else { return [] }
    return Skeleton(of: outline, size: CGSize(width: 640, height: 260), fine: fine).strokes
  }
}
