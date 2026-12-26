import SwiftUI

/// A few small signs on a raised plate over the foot of a page: what is done with it most often.
struct PageSigns: View {
  struct Sign: Identifiable {
    let icon: IconArt
    /// In its tooltip.
    let name: String
    /// For VoiceOver, with the page that it is about.
    let spoken: String
    var isEnabled = true
    let action: () -> Void

    var id: String { icon.rawValue }
  }

  /// Between the plate and the foot of the page.
  private static let lift: CGFloat = 5
  /// Between two signs, so that nobody hits the other one.
  private static let spacing: CGFloat = 6

  let signs: [Sign]
  let size: PagesSize
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.signs)
    HStack(spacing: Self.spacing) {
      ForEach(signs) { sign in
        SignButton(sign: sign, size: size)
      }
    }
    .padding(Measure.signPadding)
    .background {
      shape.fill(Palette.raised.color)
      shape.strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.6 : 0.16).color, lineWidth: 1)
    }
    .casting([CastShadow(y: 1, blur: 3, strength: 0.35), CastShadow(y: 5, blur: 14, strength: 0.45)], from: shape)
    .contentShape(shape)
    // Between two signs it isn't the page that is pressed.
    .onTapGesture {}
    .answersToPointer()
    .transition(.opacity)
  }

  /// Where the plate lies on a page, from the top left of it.
  static func frame(of count: Int, on page: CGSize, size: PagesSize) -> CGRect {
    let plate = CGSize(
      width: CGFloat(count) * size.sign + CGFloat(max(count - 1, 0)) * spacing + 2 * Measure.signPadding,
      height: size.sign + 2 * Measure.signPadding)
    return CGRect(
      x: (page.width - plate.width) / 2, y: max(page.height - plate.height - lift, 0), width: plate.width,
      height: plate.height)
  }
}

private struct SignButton: View {
  let sign: PageSigns.Sign
  let size: PagesSize
  @FocusState private var isFocused: Bool
  @Themed private var theme

  var body: some View {
    QuietButton(
      name: sign.spoken, help: sign.name, size: CGSize(width: size.sign, height: size.sign), hasFocus: isFocused,
      action: sign.action
    ) {
      Icon(sign.icon, size: size.signIcon).foregroundStyle(theme.toolText.color)
    }
    .focused($isFocused)
    .disabled(!sign.isEnabled)
  }
}

extension View {
  /// Lays signs over the foot of a page that begins at the top of this view. The view keeps its size.
  func signs(_ isShown: Bool, on page: CGSize, size: PagesSize, _ signs: @escaping () -> [PageSigns.Sign]) -> some View
  {
    modifier(SignsOver(isShown: isShown, page: page, size: size, signs: signs))
  }
}

private struct SignsOver: ViewModifier {
  let isShown: Bool
  let page: CGSize
  let size: PagesSize
  let signs: () -> [PageSigns.Sign]
  @Themed private var theme

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .top) {
        if isShown {
          let signs = signs()
          PageSigns(signs: signs, size: size)
            .fixedSize()
            .padding(.top, PageSigns.frame(of: signs.count, on: page, size: size).minY)
        }
      }
      .animation(theme.animation(.hover), value: isShown)
  }
}
