import SwiftUI

/// Where the pages lie that aren't in the copy, a little tilted, under the ones that are. While there are none it is only
/// there for pages in hand.
struct StayingPlace: View {
  let pages: [StayingPage]
  let size: PagesSize
  let width: CGFloat
  let layout: StayingLayout
  let words: StayingWords
  let picture: @MainActor (PageItem.ID) -> PageImages
  /// Pages in hand would be left out if they were let go of.
  let isOver: Bool
  /// Those that are in the hand or on their way. Their place is kept free.
  let away: Set<PageItem.ID>
  /// The one whose signs stay, also without a pointer on it.
  @Binding var opened: PageItem.ID?
  /// Of the signs on all pages.
  let press: DoublePress
  let onPutBack: (PageItem.ID) -> Void
  let onDelete: (PageItem.ID) -> Void

  @Themed private var theme

  var body: some View {
    let names = Words.current.pages
    let shape = RoundedRectangle.rounded(Corner.staying)
    ZStack(alignment: .top) {
      VStack(spacing: StayingWords.spacing) {
        Text(names.leftOut)
          .font(Font(words.titleFont))
          .foregroundStyle(theme.soft.color)
          .frame(height: words.titleHeight)
          .accessibilityAddTraits(.isHeader)
        if !pages.isEmpty {
          Text(names.leftOutNote)
            .font(Font(words.noteFont))
            .foregroundStyle(theme.faint.color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: words.noteHeight)
        }
      }
      .lineSpacing(StayingWords.lineSpacing)
      .multilineTextAlignment(.center)
      .padding(.horizontal, StayingWords.side)
      .padding(.top, StayingLayout.edge)
      ForEach(Array(zip(pages, layout.tops)), id: \.0.id) { page, top in
        StayingSheet(
          page: page, size: size, images: picture(page.id), isAway: away.contains(page.id), isOpened: opened == page.id,
          press: press, onPress: { opened = opened == page.id ? nil : page.id }, onPutBack: { onPutBack(page.id) },
          onDelete: { onDelete(page.id) }
        )
        .offset(y: top)
        .transition(.opacity.animation(theme.animation(.hover)))
      }
    }
    .frame(
      width: width, height: pages.isEmpty ? StayingLayout.edge + words.titleHeight + StayingLayout.foot : layout.height,
      alignment: .top
    )
    .background {
      let ground = Palette.shade.opacity(isOver ? 0.12 : 0.26)
      shape.fill(
        ground.color.shadow(.inner(color: Palette.shade.opacity(0.5).color, radius: 3, y: 1)))
      shape.fill(Palette.sage.opacity(isOver ? 0.2 : 0).color)
      shape.strokeBorder(
        Palette.sage.opacity(isOver ? 0.7 : theme.increasesContrast ? 0.5 : 0).color, lineWidth: 1)
    }
    .animation(theme.animation(.hover), value: isOver)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(names.leftOut)
  }
}

/// Over the pages, where it never scrolls away: how many are left out, and the way to them.
struct LeftOutRow: View {
  static let height: CGFloat = 32

  let count: Int
  let width: CGFloat
  /// Pages in hand would be left out if they were let go of.
  let isOver: Bool
  let onGo: () -> Void
  @FocusState private var isFocused: Bool
  @Themed private var theme

  var body: some View {
    let words = Words.current.pages
    let size = CGSize(width: width, height: Measure.press)
    QuietButton(
      name: words.leftOutCount(count), help: words.leftOutGo, size: size, corner: Corner.large, hasFocus: isFocused,
      action: onGo
    ) {
      HStack(spacing: 4) {
        Text(words.leftOutCount(count)).font(theme.font(.second).monospacedDigit()).lineLimit(1)
        Icon(.next, size: 12)
      }
      .foregroundStyle((isOver ? theme.text : theme.soft).color)
    }
    .focused($isFocused)
    // The same ground as the place that it leads to.
    .background(Palette.shade.opacity(0.26).color, in: .rounded(Corner.large))
    .overlay { LeavingLight(corner: Corner.large, isOver: isOver) }
    .answersToPointer()
    .frame(height: Self.height, alignment: .top)
  }
}

/// While pages are carried and none is left out yet, the head of the pages is the place for it. It is in sight wherever
/// the pages have been scrolled to.
struct LeaveOutTarget: View {
  let isOver: Bool
  @Themed private var theme

  var body: some View {
    HStack(spacing: 6) {
      Icon(.leaveOut, size: 16)
      Text(Words.current.pages.leaveOutThese(1)).font(theme.font(.button)).lineLimit(1)
    }
    .foregroundStyle((isOver ? theme.text : theme.soft).color)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.shade.opacity(0.42).over(Palette.desk).color, in: .rounded(Corner.large))
    .overlay { LeavingLight(corner: Corner.large, isOver: isOver) }
    .padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Over a place that pages in hand can go to.
private struct LeavingLight: View {
  let corner: CGFloat
  let isOver: Bool
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(corner)
    ZStack {
      shape.fill(Palette.sage.opacity(isOver ? 0.2 : 0).color)
      shape.strokeBorder(Palette.sage.opacity(isOver ? 0.7 : theme.increasesContrast ? 0.5 : 0).color, lineWidth: 1)
    }
    .animation(theme.animation(.hover), value: isOver)
    .allowsHitTesting(false)
  }
}

/// One of them. A press shows what can be done with it.
private struct StayingSheet: View {
  let page: StayingPage
  let size: PagesSize
  let images: PageImages
  let isAway: Bool
  let isOpened: Bool
  let press: DoublePress
  let onPress: () -> Void
  let onPutBack: () -> Void
  let onDelete: () -> Void

  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    let words = Words.current
    let room = CGSize(width: size.thumb, height: PageShape.height(page.aspect, at: size.thumb))
    TiltedPage(images: images, room: room)
      .opacity(isAway ? 0 : 1)
      .focusRing(isFocused, corner: 0, on: .green)
      .contentShape(Rectangle())
      .onTapGesture(perform: onPress)
      .focusable(interactions: .activate)
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(keys: [.space, .return]) { _ in
        onPress()
        return .handled
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(page.name)
      .accessibilityValue(words.margin.leftOut)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction(.default, onPress)
      .accessibilityAction(named: words.margin.putBack, onPutBack)
      .accessibilityAction(named: words.pages.delete, onDelete)
      .signs((isHovered || isOpened) && !isAway, on: room, size: size) {
        [
          PageSigns.Sign(icon: .putBack, name: words.margin.putBack, spoken: words.margin.putBackNamed(page.name)) {
            if !press.isLeftOver(on: page.id) { onPutBack() }
          },
          PageSigns.Sign(icon: .delete, name: words.pages.delete, spoken: words.pages.delete + " " + page.name) {
            if !press.isLeftOver(on: page.id) { onDelete() }
          },
        ]
      }
      .onHover { isHovered = $0 }
      .contextMenu {
        Button(words.menus.putBack, action: onPutBack)
        Button(words.menus.deletePages(1), action: onDelete)
      }
      .accessibilityHidden(isAway)
  }
}

/// A page that isn't in the copy, lying a little crooked.
struct TiltedPage: View {
  static let tilt = Angle.degrees(-1.6)

  let images: PageImages
  let room: CGSize
  /// From 0, straight, to 1.
  var progress: Double = 1
  var shadow = CastShadow.staying

  var body: some View {
    ThumbPaper(images: images)
      .frame(width: room.width, height: room.height)
      .casting(shadow)
      .rotationEffect(Self.tilt * progress)
  }
}

/// A page on its way to where it stays, or back among the others. It can be turned round at any point.
struct PageFlight: Identifiable, Equatable {
  let id: PageItem.ID
  let aspect: CGFloat
  var goesAway: Bool
  /// Its top among the pages of the copy, and where it stays. The one that it goes to may still move.
  var above: CGFloat
  var below: CGFloat
}

struct FlyingPage: View {
  let flight: PageFlight
  let images: PageImages
  let width: CGFloat
  let onLanding: () -> Void

  @Themed private var theme
  /// 0 among the pages of the copy and 1 where it stays.
  @State private var progress: Double?
  @State private var turns = 0

  var body: some View {
    PageInTheAir(flight: flight, images: images, width: width, progress: progress ?? (flight.goesAway ? 0 : 1))
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .onAppear { go() }
      .onChange(of: flight.goesAway) { go() }
  }

  private func go() {
    turns += 1
    let turn = turns
    if progress == nil { progress = flight.goesAway ? 0 : 1 }
    withAnimation(theme.animation(.note), completionCriteria: .logicallyComplete) {
      progress = flight.goesAway ? 1 : 0
    } completion: {
      // Turned round before it arrived: that flight ends somewhere else.
      if turn == turns { onLanding() }
    }
  }
}

/// It is worked out again for every step, because where it goes may move meanwhile.
private struct PageInTheAir: View, Animatable {
  let flight: PageFlight
  let images: PageImages
  let width: CGFloat
  var progress: Double

  nonisolated var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  var body: some View {
    TiltedPage(
      images: images,
      room: CGSize(width: width, height: PageShape.height(flight.aspect, at: width)), progress: progress,
      shadow: CastShadow.lifted
    )
    .offset(y: flight.above + (flight.below - flight.above) * progress)
  }
}
