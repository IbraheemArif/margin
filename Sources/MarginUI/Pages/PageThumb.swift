import SwiftUI

/// One page as the strip shows it.
public struct PageItem: Identifiable, Equatable {
  public let id: String
  /// The number under it.
  public var number: Int
  /// A picture of the page, if it is known already. Otherwise the list asks for it.
  public var image: Image?
  /// Height divided by width, as the page is seen.
  public var aspect: CGFloat

  public init(id: String, number: Int, image: Image?, aspect: CGFloat = 792 / 612) {
    self.id = id
    self.number = number
    self.image = image
    self.aspect = aspect
  }

  package func height(at width: CGFloat) -> CGFloat { PageShape.height(aspect, at: width) }
}

/// A page that isn't in the copy. It has no number.
public struct StayingPage: Identifiable, Equatable {
  public let id: PageItem.ID
  /// What it is called by: its first words.
  public var name: String
  public var aspect: CGFloat

  public init(id: PageItem.ID, name: String, aspect: CGFloat) { (self.id, self.name, self.aspect) = (id, name, aspect) }
}

/// Very long or very wide pages keep a size that can be pressed. One sees where they begin then, and not all of them.
public enum PageShape {
  public static func shown(_ aspect: CGFloat) -> CGFloat { min(max(aspect, 0.35), 2.4) }

  /// How high a page is that is shown this wide, in whole points.
  public static func height(_ aspect: CGFloat, at width: CGFloat) -> CGFloat { (width * shown(aspect)).rounded() }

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

/// What there is of a page among the small ones. Of a very long or very wide one it is the beginning.
public struct PageImages: Equatable {
  /// At least as sharp as the screen. Nil while it is being drawn.
  public var sharp: Image?
  /// A tiny one from when the page was seen before, to be shown until then.
  public var soft: Image?
  /// The paper is dark, and is so already while there is no picture.
  public var isDark: Bool

  public init(sharp: Image? = nil, soft: Image? = nil, isDark: Bool = false) {
    (self.sharp, self.soft, self.isDark) = (sharp, soft, isDark)
  }
}

/// A page among the small ones: white paper, and the picture on it as soon as there is one. It comes softly, so that
/// nothing flashes while somebody scrolls.
package struct ThumbPaper: View {
  /// What white paper becomes on the desk while it is dark.
  private static let dark = Tint(0x1A241F)

  private let images: PageImages
  @Themed private var theme

  package init(images: PageImages) { self.images = images }

  package var body: some View {
    ZStack {
      images.isDark ? Self.dark.color : Color.white
      if let soft = images.soft { soft.resizable().interpolation(.high) }
      if let sharp = images.sharp { sharp.resizable().interpolation(.high).transition(.opacity) }
    }
    .animation(theme.reducesMotion ? nil : theme.animation(.hover), value: images.sharp == nil)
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
  let images: PageImages
  let width: CGFloat
  let isCurrent: Bool
  let isSelected: Bool
  let isHovered: Bool
  let hasFocus: Bool
  let numberHeight: CGFloat

  @Themed private var theme

  nonisolated static func == (a: PageThumb, b: PageThumb) -> Bool {
    MainActor.assumeIsolated {
      a.page == b.page && a.images == b.images && a.width == b.width && a.isCurrent == b.isCurrent
        && a.isSelected == b.isSelected
        && a.isHovered == b.isHovered && a.hasFocus == b.hasFocus && a.numberHeight == b.numberHeight
    }
  }

  var body: some View {
    VStack(spacing: PagesSize.overNumber) {
      let room = CGSize(width: width, height: page.height(at: width))
      ThumbPaper(images: images)
        .frame(width: room.width, height: room.height)
        .castingUnderPaper(CastShadow.thumb)
        .overlay {
          Rectangle()
            .inset(by: -(Measure.focusDistance + ringWidth))
            .strokeBorder(Palette.sage.color, lineWidth: ringWidth)
            .opacity(isCurrent ? 1 : isHovered ? 0.4 : 0)
            // Only the ring. Fading the whole page with it would draw every page again for each step.
            .animation(theme.animation(.hover), value: isCurrent)
        }
      Text(String(page.number))
        .font(theme.font(isCurrent || isSelected ? .numberCurrent : .number).monospacedDigit())
        .foregroundStyle((isCurrent || isSelected ? theme.text : theme.faint).color)
        .frame(height: numberHeight)
        // Letters that change from one weight to another are slow to draw, and nobody sees it.
        .transaction { $0.animation = nil }
    }
    .background {
      RoundedRectangle.rounded(Corner.large)
        .fill(theme.wash(Palette.sage, 0.2, on: Palette.desk))
        // As far at both sides, and round at both: the bar of a mouse at the right begins behind it.
        .padding(EdgeInsets(top: -8, leading: -8, bottom: -2, trailing: -8))
        .opacity(isSelected ? 1 : 0)
    }
    .contentShape(Rectangle().inset(by: -8))
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isSelected)
  }

  /// The ring is heavier while the arrow keys move it.
  private var ringWidth: CGFloat { hasFocus ? 3 : Measure.focusWidth }
}
