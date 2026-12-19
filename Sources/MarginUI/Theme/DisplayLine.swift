import SwiftUI

/// One line of Margin Display. It takes up the line height of the design, not the larger box the font asks for.
public struct DisplayLine: View {
  private let text: String
  private let type: DisplayType
  private let scale: CGFloat
  @Themed private var theme

  /// - Parameter scale: For the empty window, whose headline grows with the window.
  public init(_ text: String, type: DisplayType, scale: CGFloat = 1) {
    self.text = text
    self.type = type
    self.scale = scale
  }

  public var body: some View {
    let size = type.size * theme.displayScale * scale
    Text(text)
      .font(Font(DisplayFont.font(size: size)))
      .tracking(size * type.tracking)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      // The font asks for more height than the line has. Without this the letters would shrink to fit.
      .fixedSize(horizontal: false, vertical: true)
      .frame(height: (size * type.lineHeight).rounded())
  }
}
