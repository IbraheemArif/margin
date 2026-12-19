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

/// The title bar's ground, with the soft shadow it lays on whatever scrolls under it.
public struct BarGround: View {
  public init() {}

  public var body: some View {
    Palette.bar.color
      .overlay(alignment: .bottom) {
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.3), startPoint: .top, endPoint: .bottom)
          .overlay(alignment: .top) { Palette.shade.opacity(0.35).color.frame(height: 1) }
          .frame(height: 24)
          .offset(y: 24)
          .allowsHitTesting(false)
      }
      .accessibilityHidden(true)
  }
}

/// The strip beside the page. It is darkest where the page lies on it.
public struct MarginGround: View {
  private let paperTop: CGFloat?

  /// - Parameter paperTop: Where the paper beside it starts, from the top of the strip. Its shadow starts there too.
  ///   Nil leaves the paper's shadow out.
  public init(paperTop: CGFloat? = 0) {
    self.paperTop = paperTop
  }

  public var body: some View {
    GeometryReader { proxy in
      let width = max(proxy.size.width, 1)
      LinearGradient(
        stops: [
          .init(color: Palette.marginEdge.color, location: 0),
          .init(color: Palette.marginNear.color, location: 14 / width),
          .init(color: Palette.margin.color, location: 46 / width),
          .init(color: Palette.marginLit.color, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
      if let paperTop {
        let top = max(paperTop, -Self.softness)
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.42), startPoint: .leading, endPoint: .trailing)
          .frame(width: 52, height: max(proxy.size.height - top, 0))
          .mask(alignment: .top) {
            VStack(spacing: 0) {
              LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.softness)
              Color.black
            }
          }
          .offset(y: top)
      }
    }
    .clipped()
    .accessibilityHidden(true)
  }

  private static let softness: CGFloat = 30
}

/// Said by a sheet with something on it that would be gone with it, such as a name that was just written. A click beside
/// it does nothing then.
public struct HoldsWork: PreferenceKey {
  public static let defaultValue = false
  public static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Dims the window behind a sheet, and closes the sheet when it is clicked.
public struct Veil: View {
  private let onClose: (() -> Void)?
  @Themed private var theme
  @State private var press = DoublePress()

  public init(onClose: (() -> Void)? = nil) {
    self.onClose = onClose
  }

  public var body: some View {
    theme.veil
      .contentShape(Rectangle())
      .onTapGesture { if !press.isSecond() { onClose?() } }
      // Escape and the sheet's own buttons do the same, and they have names.
      .accessibilityHidden(true)
  }
}
