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

  /// Very long or very wide pages keep a size that can be pressed.
  var height: CGFloat { (Measure.thumb * min(max(aspect, 0.35), 2.4)).rounded() }
}

/// A page picture, or plain paper until there is one.
struct PagePicture: View {
  let image: Image?

  @Themed private var theme

  var body: some View {
    ZStack {
      Color.white
      if let image {
        image
          .resizable()
          .interpolation(.high)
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
      PagePicture(image: page.image)
        .frame(width: Measure.thumb, height: page.height)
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
      RoundedRectangle(cornerRadius: Corner.large, style: .circular)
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
