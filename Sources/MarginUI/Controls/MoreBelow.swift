import SwiftUI

/// Something that scrolls, and says so while there is more under it: its foot fades, and a quiet line goes there when it is
/// pressed. The Mac's own bar only comes once somebody scrolls.
struct MoreBelow<Content: View>: View {
  let ground: Ground
  private let beside: CGFloat
  private let leading: CGFloat
  private let indicators: ScrollIndicatorVisibility
  private let content: Content

  /// The least that is worth saying. Less is only the room under the last line.
  private static var least: CGFloat { 12 }
  private static var fade: CGFloat { 18 }
  private static var line: CGFloat { 28 }

  @Themed private var theme
  /// How far down the content ends, from the top of what is seen.
  @State private var end: CGFloat = 0
  @State private var isHovered = false
  @Namespace private var space

  /// - Parameters:
  ///   - leading: Where the words of the content begin, and so the line under them.
  ///   - beside: Kept free at the right for the scroll bar. The content is as wide with a bar as without one.
  init(
    on ground: Ground, leading: CGFloat = 0, beside: CGFloat = 0,
    indicators: ScrollIndicatorVisibility = .automatic,
    @ViewBuilder content: () -> Content
  ) {
    self.ground = ground
    self.beside = beside
    self.leading = leading
    self.indicators = indicators
    self.content = content()
  }

  var body: some View {
    GeometryReader { window in
      let hasMore = end - window.size.height > Self.least
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          VStack(spacing: 0) {
            content
            Color.clear.frame(height: 1).id("foot").accessibilityHidden(true)
          }
          .frame(width: max(window.size.width - beside, 0))
          .frame(maxWidth: .infinity, alignment: .leading)
          // Whole points, so that a step of scrolling that changes nothing here draws nothing.
          .onGeometryChange(for: CGFloat.self) { [space] in
            $0.frame(in: .named(space)).maxY.rounded()
          } action: {
            end = $0
          }
        }
        .coordinateSpace(.named(space))
        .scrollIndicators(indicators)
        .mask {
          VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
              .frame(height: hasMore ? Self.fade : 0)
            Color.clear.frame(height: hasMore ? theme.line(Self.line) : 0)
          }
        }
        .overlay(alignment: .bottomLeading) {
          if hasMore {
            Button {
              withAnimation(theme.movement(.travel)) { proxy.scrollTo("foot", anchor: .bottom) }
            } label: {
              HStack(spacing: 5) {
                Text(Words.moreBelow)
                Image(systemName: "chevron.down").font(.system(size: 9 * theme.textScale, weight: .semibold))
              }
              .font(.system(size: 12 * theme.textScale, weight: .semibold))
              .foregroundStyle((isHovered ? strong : soft).color)
              .padding(.leading, leading)
              .frame(maxWidth: .infinity, minHeight: theme.line(Self.line), alignment: .leading)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            // Whoever hears the window hears all of the list anyway.
            .accessibilityHidden(true)
          }
        }
      }
    }
  }

  private var soft: Tint { ground == .warm ? theme.margin.soft : theme.paperSoft }
  private var strong: Tint { ground == .warm ? theme.margin.text : Palette.ink }
}

extension Words {
  static let moreBelow = "More below"
}
