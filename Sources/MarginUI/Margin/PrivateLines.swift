import SwiftUI

/// The kinds and the details of what was found, line by line, where the margin is made with SwiftUI. There can be a hundred
/// thousand, so the lines themselves are drawn by one view, see `PrivateLinesView`.
struct PrivateLines: View {
  let kinds: [PrivateList.Kind]
  let canHide: Bool
  let current: Int?
  let detail: (Int) -> PrivateList.Detail
  let actions: PrivateList.Actions
  @Themed private var theme

  var body: some View {
    LinesHost(
      content: PrivateLinesView.Content(
        kinds: kinds, canHide: canHide, current: current, detail: detail, actions: actions, theme: theme)
    )
    .softEdges()
    .padding(.top, 4)
  }

  private struct LinesHost: NSViewRepresentable {
    let content: PrivateLinesView.Content

    func makeNSView(context: Context) -> PrivateLinesScroll { PrivateLinesScroll(content) }
    func updateNSView(_ view: PrivateLinesScroll, context: Context) { view.lines.show(content) }
  }
}

extension View {
  /// Of a list on the margin. A bar would lie on the numbers on a Mac with a mouse, and that it goes on is seen here.
  func softEdges() -> some View {
    scrollIndicators(.never).mask {
      VStack(spacing: 0) {
        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
          .frame(height: PrivateLinesScroll.softTop)
        Color.black
        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
      }
    }
  }
}

/// A box that is ticked or not.
struct MarginBox: View {
  let isOn: Bool
  @Themed private var theme

  static let side: CGFloat = 17
  static let corner: CGFloat = 5

  var body: some View {
    let shape = RoundedRectangle.rounded(Self.corner)
    ZStack {
      shape.fill((isOn ? Palette.deep : Palette.paper.opacity(0.5)).color)
      shape.strokeBorder(theme.margin.box.color, lineWidth: 1.5).opacity(isOn ? 0 : 1)
      if isOn { Icon(.done, size: 12, weight: 2.4).foregroundStyle(Palette.cream.color) }
    }
    .frame(width: Self.side, height: Self.side)
  }
}
