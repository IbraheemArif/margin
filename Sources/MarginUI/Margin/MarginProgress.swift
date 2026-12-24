import SwiftUI

/// How far something is, as a thin line on the margin.
struct MarginProgress: View {
  /// From 0 to 1.
  let part: Double
  /// What is being done, for VoiceOver.
  let name: String
  @Themed private var theme

  static let height: CGFloat = 4

  var body: some View {
    Capsule().fill(theme.margin.hairline.color)
      .overlay(alignment: .leading) {
        GeometryReader { room in
          Capsule().fill(Palette.find.color).frame(width: max(room.size.width * min(max(part, 0.04), 1), 4))
        }
      }
      .frame(height: Self.height)
      .animation(theme.animation(.hover), value: part)
      .accessibilityElement()
      .accessibilityLabel(name)
      .accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
      .accessibilityAddTraits(.updatesFrequently)
  }
}
