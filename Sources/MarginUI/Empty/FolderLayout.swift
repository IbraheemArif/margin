import CoreGraphics

/// How large the folder is that lies open in the window before anything else is, and where it lies.
struct FolderLayout: Equatable {
  /// From the top left of what is under the title bar.
  let frame: CGRect
  let isLarge: Bool
  /// Of the question, which grows with the folder.
  let headline: CGFloat
  /// From the edges of a leaf to what is on it.
  let padding: CGFloat

  private static let usual = CGSize(width: 1040, height: 640)
  private static let large = CGSize(width: 1560, height: 920)
  /// The desk to be seen round it at least.
  private static let desk: CGFloat = 32

  /// - Parameter size: Of the window without its title bar.
  init(in size: CGSize) {
    isLarge = Measure.isLarge(CGSize(width: size.width, height: size.height + Measure.bar))
    let most = isLarge ? Self.large : Self.usual
    let width = min(most.width, max(size.width - 2 * Self.desk, 0)).rounded(.down)
    let height = min(most.height, max(size.height - 2 * Self.desk, 0)).rounded(.down)
    frame = CGRect(
      x: ((size.width - width) / 2).rounded(), y: ((size.height - height) * 0.46).rounded(), width: width,
      height: height)
    let scale = min(width / Self.usual.width, height / Self.usual.height)
    headline = 0.84 * scale
    padding = min(max((52 * scale).rounded(), 36), 64)
  }
}
