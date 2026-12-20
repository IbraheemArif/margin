import SwiftUI

/// One page as the strip shows it.
public struct PageItem: Identifiable, Equatable {
  public let id: String
  /// The number under it.
  public var number: Int
  /// A picture of the page, at least twice the strip's width in pixels. Nil while it is being drawn.
  public var image: Image?
  /// Height divided by width, as the page is seen.
  public var aspect: CGFloat

  public init(id: String, number: Int, image: Image?, aspect: CGFloat = 792 / 612) {
    self.id = id
    self.number = number
    self.image = image
    self.aspect = aspect
  }

  func with(_ image: Image?) -> PageItem {
    var item = self
    item.image = image
    return item
  }

  package var height: CGFloat { (Measure.thumb * PageShape.shown(aspect)).rounded() }
}

/// Very long or very wide pages keep a size that can be pressed. One sees where they begin then, and not all of them.
public enum PageShape {
  public static func shown(_ aspect: CGFloat) -> CGFloat { min(max(aspect, 0.35), 2.4) }

  /// How large all of a page is if its beginning fills this much room.
  public static func whole(_ aspect: CGFloat, filling room: CGSize) -> CGSize {
    let shape = room.height / max(room.width, 1)
    // Nearly the same is the same, and stays sharp.
    if abs(aspect / max(shape, 0.001) - 1) < 0.03 { return room }
    return aspect > shape
      ? CGSize(width: room.width, height: room.width * aspect)
      : CGSize(width: room.height / max(aspect, 0.001), height: room.height)
  }
}

/// A page picture, or plain paper until there is one.
struct PagePicture: View {
  let image: Image?
  /// Of all of the page. Without it the picture is as large as the paper.
  var whole: CGSize?

  @Themed private var theme

  var body: some View {
    ZStack {
      Color.white
      if let image {
        Color.clear
          .overlay(alignment: .topLeading) {
            image.resizable().interpolation(.high).frame(width: whole?.width, height: whole?.height)
          }
          .clipped()
          .transition(.opacity)
      } else {
        // Paper that waits: a little of the desk shows through, so it isn't taken for an empty page.
        Palette.desk.opacity(0.16).color
          .transition(.opacity)
      }
    }
    .animation(theme.animation(.hover), value: image == nil)
  }
}

struct PageThumb: View, Equatable {
  let page: PageItem
  let isCurrent: Bool
  let isSelected: Bool
  let hasFocus: Bool
  let numberHeight: CGFloat

  @Themed private var theme
  @State private var isHovered = false

  nonisolated static func == (a: PageThumb, b: PageThumb) -> Bool {
    MainActor.assumeIsolated {
      a.page == b.page && a.isCurrent == b.isCurrent && a.isSelected == b.isSelected && a.hasFocus == b.hasFocus
        && a.numberHeight == b.numberHeight
    }
  }

  var body: some View {
    VStack(spacing: 7) {
      let room = CGSize(width: Measure.thumb, height: page.height)
      PagePicture(image: page.image, whole: PageShape.whole(page.aspect, filling: room))
        .frame(width: room.width, height: room.height)
        .casting(CastShadow.thumb)
        .overlay {
          Rectangle()
            .inset(by: -(Measure.focusDistance + ringWidth))
            .strokeBorder(Palette.sage.color, lineWidth: ringWidth)
            .opacity(isCurrent ? 1 : isHovered ? 0.4 : 0)
            // Only the ring. Fading the whole page with it would draw every page again for each step.
            .animation(theme.animation(.hover), value: isCurrent)
        }
      Text(String(page.number))
        .font(theme.font(isCurrent ? .numberCurrent : .number).monospacedDigit())
        .foregroundStyle((isCurrent ? theme.text : theme.faint).color)
        .frame(height: numberHeight)
        // Letters that change from one weight to another are slow to draw, and nobody sees it.
        .transaction { $0.animation = nil }
    }
    .background {
      RoundedRectangle.rounded(Corner.large)
        .fill(theme.wash(Palette.sage, 0.2, on: Palette.desk))
        .padding(EdgeInsets(top: -8, leading: -12, bottom: -2, trailing: -12))
        .opacity(isSelected ? 1 : 0)
    }
    .contentShape(Rectangle().inset(by: -8))
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isSelected)

  }

  /// The ring is heavier while the arrow keys move it.
  private var ringWidth: CGFloat { hasFocus ? 3 : Measure.focusWidth }
}
