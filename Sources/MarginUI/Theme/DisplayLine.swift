import SwiftUI

/// One line of Margin Display, or two where one has no room. It takes up the line height of the design, not the larger box the font asks for.
public struct DisplayLine: View {
  private let text: String
  private let type: DisplayType
  private let scale: CGFloat
  private let lines: Int
  @Themed private var theme

  /// - Parameter scale: For the empty window, whose headline grows with the window.
  public init(_ text: String, type: DisplayType, scale: CGFloat = 1, lines: Int = 1) {
    self.text = text
    self.type = type
    self.scale = scale
    self.lines = lines
  }

  public var body: some View {
    let size = type.size * theme.displayScale * scale
    Text(text)
      .font(Font(DisplayFont.font(size: size)))
      .tracking(size * type.tracking)
      .lineLimit(lines)
      .minimumScaleFactor(0.7)
      // The font asks for more height than the line has. Without this the letters would shrink to fit.
      .fixedSize(horizontal: false, vertical: true)
      .frame(height: Self.height(type, size: size, lines: lines))
  }

  /// A second line is as far from the first one as the font sets it.
  static func height(_ type: DisplayType, size: CGFloat, lines: Int) -> CGFloat {
    let font = DisplayFont.font(size: size)
    let next = CGFloat(lines - 1) * (font.ascender - font.descender + font.leading)
    return (size * type.lineHeight + next).rounded()
  }
}
