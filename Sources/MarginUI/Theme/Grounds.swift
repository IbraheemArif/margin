import SwiftUI

/// The desk behind the pages, lit from the top.
public struct DeskGround: View {
  public init() {}

  public var body: some View {
    EllipticalGradient(
      stops: [.init(color: Palette.deskLit.color, location: 0), .init(color: Palette.desk.color, location: 1)],
      center: UnitPoint(x: 0.5, y: 0.18), startRadiusFraction: 0, endRadiusFraction: 0.62
    )
    .background(Palette.desk.color)
    .accessibilityHidden(true)
  }
}

/// The ground of the title bar and of the toolbar under it. The last of them lays a soft shadow on whatever scrolls under
/// it.
public struct BarGround: View {
  private let casts: Bool

  public init(casts: Bool = true) { self.casts = casts }

  public var body: some View {
    Palette.bar.color
      .overlay(alignment: .bottom) {
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.3), startPoint: .top, endPoint: .bottom)
          .overlay(alignment: .top) { Palette.shade.opacity(0.35).color.frame(height: 1) }
          .frame(height: 24)
          .offset(y: 24)
          .opacity(casts ? 1 : 0)
          .allowsHitTesting(false)
      }
      .accessibilityHidden(true)
  }
}

/// Dims the window behind a sheet, and closes the sheet when it is clicked.
public struct Veil: View {
  private let isClear: Bool
  private let onClose: (() -> Void)?
  @Themed private var theme
  @State private var press = DoublePress()

  /// - Parameter isClear: What lies behind is there to be read as well.
  public init(isClear: Bool = false, onClose: (() -> Void)? = nil) {
    self.isClear = isClear
    self.onClose = onClose
  }

  public var body: some View {
    (isClear ? Color.clear : theme.veil)
      .contentShape(Rectangle())
      .onTapGesture { if !press.isSecond() { onClose?() } }
      // Escape and the sheet's own buttons do the same, and they have names.
      .accessibilityHidden(true)
  }
}
