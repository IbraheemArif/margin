import SwiftUI

/// The raised ground of what lies over the window: a card from the bar, and messages.
struct RaisedPlate: View {
  var corner = Corner.message
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(corner)
    shape.fill(Palette.raised.color)
      .overlay { TopLight(corner: corner).fill(Tint.white.opacity(0.1).color) }
      .overlay {
        ParallelRectangle(corner: corner, insetAmount: -1)
          .strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.5 : 0.14).color, lineWidth: 1)
      }
      .casting(CastShadow.raised, from: shape)
  }
}
