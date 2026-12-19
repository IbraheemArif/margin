import AppKit
import MarginUI
import SwiftUI

/// The pictures, and what is in each.
@MainActor
struct Gallery {
  let art: Art
  let snapshot: Snapshot
  let out: URL
  let names: [String]

  func draw() throws {
    let stages = try Stages(art: art, snapshot: snapshot)
    try drawWindows(stages)
    try drawPieces(stages)
    try drawLimits(stages)
  }

  func picture<Content: View>(
    _ name: String, size: CGSize, scale: CGFloat = 2, appearance: NSAppearance.Name = .darkAqua,
    @ViewBuilder content: () throws -> Content
  ) throws {
    guard names.isEmpty || names.contains(where: { name.contains($0) }) else { return }
    let image = try snapshot.image(of: content(), size: size, scale: scale, appearance: appearance)
    try snapshot.write(image, to: out.appending(path: "\(name).png"))
    print(name)
  }
}
