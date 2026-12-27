import SwiftUI

/// The margin: a warm sheet at the right of the paper, like the other leaf of a folder. Notes, the contents and the list
/// of private details all lie on it, and find out from it how wide it is.
///
/// It is `Measure.arrowReach` wider than the sheet itself, on the left, because the arrows cross the paper's edge. Lay
/// it over the canvas with that part on the paper. That part lets clicks through.
public struct MarginSheet<Content: View>: View {
  private let width: CGFloat
  private let paperTop: CGFloat
  private let above: CGFloat
  private let grown: CGFloat
  private let content: Content

  /// - Parameters:
  ///   - paperTop: Where the paper beside it starts, from the top of the sheet. Its shadow starts there too.
  ///   - above: How much further up it begins than what lies on it.
  ///   - grown: 0 where it lies beside the paper, with corners and a shadow, and 1 where it stands alone. It has neither
  ///     then: it goes from the top to the foot of the window. In between it is on its way from one to the other.
  ///   - content: What lies on it, with the room for the arrows at its left.
  public init(
    width: CGFloat = Measure.margin, paperTop: CGFloat = 0, above: CGFloat = 0, grown: CGFloat = 0,
    @ViewBuilder content: () -> Content
  ) {
    self.width = width
    self.paperTop = paperTop
    self.above = above
    self.grown = grown
    self.content = content()
  }

  public var body: some View {
    ZStack(alignment: .topLeading) {
      MarginGround(paperTop: max(paperTop + above, -MarginGround.softness), grown: grown).equatable()
        .padding(.leading, Measure.arrowReach)
        .padding(.top, -above)
      content
    }
    .frame(width: width + Measure.arrowReach)
    .answersToPointer(leading: Measure.arrowReach)
    .environment(\.marginWidth, width)
    .environment(\.colorScheme, .light)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.margin.margin)
  }
}

/// The sheet with nothing on it. It is darkest at the fold, where the paper lies on it.
struct MarginGround: View, Equatable {
  let paperTop: CGFloat
  /// False where it is a part of something that has one shadow as a whole.
  var casts = true
  /// See `MarginSheet`.
  var grown: CGFloat = 0

  var body: some View {
    let shape: UnevenRoundedRectangle = .roundedAtRight(Corner.margin * (1 - grown))
    GeometryReader { proxy in
      let width = max(proxy.size.width, 1)
      LinearGradient(
        stops: [
          .init(color: Palette.marginEdge.color, location: 0),
          .init(color: Palette.marginNear.color, location: 12 / width),
          .init(color: Palette.margin.color, location: 44 / width),
        ], startPoint: .leading, endPoint: .trailing)
      LinearGradient(gradient: .falloff(Palette.shade, strength: 0.3), startPoint: .leading, endPoint: .trailing)
        .frame(width: Self.reach, height: max(proxy.size.height - paperTop, 0))
        .mask(alignment: .top) {
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
              .frame(height: Self.softness)
            Color.black
          }
        }
        .offset(y: paperTop)
    }
    .clipShape(shape)
    .background {
      // It falls on the desk and not on the paper, which lies higher.
      Color.clear.casting(casts && grown < 1 ? CastShadow.margin : [], from: shape)
        .opacity(1 - grown)
        .mask { Rectangle().padding(.vertical, -Self.shadow).padding(.trailing, -Self.shadow) }
    }
    .accessibilityHidden(true)
  }

  /// How far the shadow of the paper reaches, and how softly it begins.
  private static let reach: CGFloat = 16
  static let softness: CGFloat = 6
  private static let shadow: CGFloat = 100
}
