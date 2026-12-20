import SwiftUI
import UniformTypeIdentifiers

/// A document that was open before.
public struct RecentDocument: Identifiable, Equatable {
  public let id: String
  public var name: String
  /// How it stands: *One thing left*.
  public var status: String
  public var image: Image?
  /// Height divided by width of its first page.
  public var aspect: CGFloat

  public init(id: String, name: String, status: String, image: Image?, aspect: CGFloat = 792 / 612) {
    self.id = id
    self.name = name
    self.status = status
    self.image = image
    self.aspect = aspect
  }
}

/// The window before anything is open: a folder that lies open. At the left is what to do, and at the right what there is
/// to go on with. A file can be dropped anywhere on the window.
public struct EmptyWindow: View {
  private let recents: [RecentDocument]
  private let offersPractice: Bool
  private let practicePicture: Image?
  private let accepts: [UTType]
  private let onOpen: () -> Void
  private let onPractice: () -> Void
  private let onOpenRecent: (RecentDocument.ID) -> Void
  private let onDrop: ([NSItemProvider]) -> Bool

  @Themed private var theme
  @State private var isTarget: Bool

  /// - Parameters:
  ///   - recents: The last one opened first.
  ///   - accepts: The kinds of file that can be dropped.
  ///   - offersPractice: The made-up form is offered as long as there are no recent documents, and only if that is known.
  ///   - practicePicture: What it looks like.
  ///   - onPractice: Opens it.
  ///   - onDrop: Return false to refuse.
  public init(
    recents: [RecentDocument], offersPractice: Bool = true, practicePicture: Image? = nil, accepts: [UTType],
    onOpen: @escaping () -> Void, onPractice: @escaping () -> Void,
    onOpenRecent: @escaping (RecentDocument.ID) -> Void, onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.init(
      recents: recents, offersPractice: offersPractice, practicePicture: practicePicture, accepts: accepts,
      isTarget: false, onOpen: onOpen, onPractice: onPractice, onOpenRecent: onOpenRecent, onDrop: onDrop)
  }

  /// Can start as if a file were held over it, for the gallery.
  package init(
    recents: [RecentDocument], offersPractice: Bool = true, practicePicture: Image? = nil, accepts: [UTType],
    isTarget: Bool, onOpen: @escaping () -> Void, onPractice: @escaping () -> Void,
    onOpenRecent: @escaping (RecentDocument.ID) -> Void, onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.recents = recents
    self.offersPractice = offersPractice && recents.isEmpty
    self.practicePicture = practicePicture
    self.accepts = accepts
    self.onOpen = onOpen
    self.onPractice = onPractice
    self.onOpenRecent = onOpenRecent
    self.onDrop = onDrop
    _isTarget = State(initialValue: isTarget)
  }

  public var body: some View {
    GeometryReader { proxy in
      let layout = FolderLayout(in: proxy.size)
      HStack(spacing: 0) {
        OpeningLeaf(layout: layout, isTarget: isTarget, onOpen: onOpen)
          .frame(width: (layout.frame.width / 2).rounded(.down))
        recentLeaf(layout)
      }
      .frame(width: layout.frame.width, height: layout.frame.height)
      .overlay {
        // A calm line round all of it while a file is held over the window.
        ParallelRectangle(corner: Corner.margin, insetAmount: -8)
          .strokeBorder(Palette.sage.color, lineWidth: 2)
          .opacity(isTarget ? 1 : 0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      .casting(CastShadow.margin, from: RoundedRectangle.rounded(Corner.margin))
      .environment(\.marginWidth, Measure.margin(isLarge: layout.isLarge))
      .offset(x: layout.frame.minX, y: layout.frame.minY)
    }
    .contentShape(Rectangle())
    .onDrop(of: accepts, isTargeted: $isTarget) { onDrop($0) }
    .animation(theme.animation(.hover), value: isTarget)
    .environment(\.colorScheme, .dark)
  }

  /// The warm leaf, which has the ground of the margin.
  private func recentLeaf(_ layout: FolderLayout) -> some View {
    ZStack(alignment: .topLeading) {
      // The other leaf is as high as this one, and its shadow has no beginning.
      MarginGround(paperTop: -MarginGround.softness, casts: false).equatable()
      Group {
        if !recents.isEmpty {
          RecentList(recents: recents, padding: layout.padding, onOpen: onOpenRecent).transition(.opacity)
        } else if offersPractice {
          PracticeOffer(picture: practicePicture, padding: layout.padding, onOpen: onPractice).transition(.opacity)
        }
      }
      .opacity(isTarget ? 0.4 : 1)
    }
    .clipShape(.roundedAtRight(Corner.margin))
    .environment(\.colorScheme, .light)
    .animation(theme.animation(.hover), value: recents.isEmpty)
    .animation(theme.animation(.hover), value: offersPractice)
  }
}

/// The green leaf: the question, and the one large cream button. Everything else in the window is quieter.
private struct OpeningLeaf: View {
  let layout: FolderLayout
  let isTarget: Bool
  let onOpen: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.empty
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(words.headline, id: \.self) { DisplayLine($0, type: .empty, scale: layout.headline) }
      }
      .foregroundStyle(theme.text.color)
      .fixedSize()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(words.headline.joined(separator: " "))
      .accessibilityAddTraits(.isHeader)
      ZStack(alignment: .topLeading) {
        // Both are laid out, so nothing under them moves when one takes the other's place.
        paragraph(words.explanation).opacity(isTarget ? 0 : 1)
        paragraph(words.drop).opacity(isTarget ? 1 : 0).accessibilityHidden(!isTarget)
      }
      .frame(maxWidth: 400, alignment: .leading)
      .padding(.top, (26 * layout.headline).rounded())
      HStack(spacing: 0) {
        MarginButton(
          words.open, kind: .cream, size: .opening, key: .main, casts: [CastShadow(y: 6, blur: 18, strength: 0.45)],
          action: onOpen)
        Text(words.openKey)
          .font(.system(size: 13 * theme.textScale))
          .foregroundStyle(theme.soft.color)
          .padding(.leading, 18)
          .accessibilityHidden(true)
      }
      .padding(.top, 28)
      .opacity(isTarget ? 0.4 : 1)
    }
    .padding(.horizontal, layout.padding)
    // A little over the middle, where it looks as if it were in it.
    .padding(.bottom, layout.frame.height * 0.06)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background { LeafGround() }
    .accessibilityElement(children: .contain)
  }

  private func paragraph(_ text: String) -> some View {
    Text(text)
      .font(theme.font(.lead))
      .foregroundStyle(theme.soft.color)
      .lineSpacing(4.5)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// Green, lit from the top, and darker towards the fold like the warm one beside it.
private struct LeafGround: View {
  @Themed private var theme

  var body: some View {
    let shape: UnevenRoundedRectangle = .roundedAtLeft(Corner.margin)
    LinearGradient(
      colors: [Palette.deep.mixed(with: Palette.plateFoot, by: 0.5).color, Palette.deep.color], startPoint: .top,
      endPoint: .bottom
    )
    .overlay(alignment: .trailing) {
      LinearGradient(gradient: .falloff(Palette.shade, strength: 0.3), startPoint: .trailing, endPoint: .leading)
        .frame(width: 44)
    }
    .clipShape(shape)
    .overlay {
      shape.strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.5 : 0.1).color, lineWidth: 1)
    }
    .accessibilityHidden(true)
  }
}

/// What was open last, as rows. If there are more than the leaf has room for, they scroll in it.
private struct RecentList: View {
  let recents: [RecentDocument]
  let padding: CGFloat
  let onOpen: (RecentDocument.ID) -> Void

  var body: some View {
    let words = Words.current.empty
    VStack(alignment: .leading, spacing: 0) {
      MarginTitle(title: words.recents, detail: "")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .padding(EdgeInsets(top: padding - MarginTitle.top, leading: padding, bottom: 10, trailing: padding))
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          VStack(spacing: 0) {
            ForEach(recents) { recent in
              RecentRow(recent: recent, side: padding - RecentRow.room) {
                onOpen(recent.id)
              } onFocus: {
                proxy.scrollTo(recent.id)
              }
              .id(recent.id)
            }
          }
          .padding(.top, 8)
        }
        .contentMargins(.bottom, 18, for: .scrollContent)
        .scrollBounceBehavior(.basedOnSize)
        // A bar would push the rows aside on a Mac with a mouse.
        .scrollIndicators(.never)
        .mask {
          // That they go on is seen at the soft edges.
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
          }
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(words.recents)
    }
  }
}

/// A document with its first page, its name and how it stands.
private struct RecentRow: View {
  let recent: RecentDocument
  let side: CGFloat
  let action: () -> Void
  let onFocus: () -> Void

  /// The light under the pointer reaches a little further than what is in the row.
  static let room: CGFloat = 12
  private static let picture = CGSize(width: 44, height: 57)

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  var body: some View {
    let scale = Theme.marginScale(marginWidth ?? 0) > 1 ? 1.36 : 1
    let room = CGSize(width: (Self.picture.width * scale).rounded(), height: (Self.picture.height * scale).rounded())
    // All of it is shown, whatever its shape, and it keeps enough width to be seen.
    let width = min(room.width, max((room.height / max(recent.aspect, 0.01)).rounded(), 12))
    let page = CGSize(width: width, height: min(room.height, max((width * recent.aspect).rounded(), 12)))
    Button(action: action) {
      HStack(spacing: 16) {
        PagePicture(image: recent.image, whole: PageShape.whole(recent.aspect, filling: page))
          .frame(width: page.width, height: page.height)
          .casting(CastShadow.small)
          .frame(width: room.width, height: room.height)
        VStack(alignment: .leading, spacing: 3) {
          Text(recent.name)
            .font(theme.font(.name))
            .foregroundStyle(theme.margin.text.color)
            .lineLimit(1)
            .truncationMode(.middle)
          Text(recent.status)
            .font(theme.font(.second))
            .foregroundStyle(theme.margin.soft.color)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Self.room)
      .padding(.vertical, 11)
      .contentShape(Rectangle())
    }
    .buttonStyle(RecentRowStyle(onFocus: onFocus))
    .focusEffectDisabled()
    .padding(.horizontal, side)
    .help(recent.name)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(recent.name)
    .accessibilityValue(recent.status)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { action() }
  }
}

private struct RecentRowStyle: ButtonStyle {
  let onFocus: () -> Void

  func makeBody(configuration: Configuration) -> some View {
    RecentRowFace(label: configuration.label, isPressed: configuration.isPressed, onFocus: onFocus)
  }
}

private struct RecentRowFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let onFocus: () -> Void

  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let hovered = isHovered || pose.contains(.hovered)
    let focused = isFocused || pose.contains(.focused)
    label
      .background {
        ZStack(alignment: .bottom) {
          theme.wash(isPressed ? theme.margin.pressed : theme.margin.hovered, on: Palette.margin)
            .opacity(hovered || isPressed ? 1 : 0)
          theme.margin.hairline.color.frame(height: 1)
        }
      }
      .overlay {
        // Inside, because the rows lie against one another.
        RoundedRectangle.rounded(Corner.small)
          .inset(by: 2)
          .strokeBorder(Ground.warm.focus.color, lineWidth: Measure.focusWidth)
          .opacity(focused ? 1 : 0)
          .allowsHitTesting(false)
      }
      .onHover { isHovered = $0 }
      .onChange(of: isFocused) { if $1 { onFocus() } }
      .animation(theme.animation(.hover), value: hovered)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
  }
}

/// For somebody new: the made-up form, as the sheet of paper that it is.
private struct PracticeOffer: View {
  let picture: Image?
  let padding: CGFloat
  let onOpen: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.empty
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        MarginTitle(title: words.newHere, detail: "").accessibilityAddTraits(.isHeader)
        Text(words.practiceLine)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.soft.color)
          .lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
      }
      .layoutPriority(1)
      PagePicture(image: picture)
        .aspectRatio(612 / 792, contentMode: .fit)
        .casting(CastShadow.small)
        .onTapGesture(perform: onOpen)
        // The button under it says the same.
        .accessibilityHidden(true)
        .padding(.vertical, 20)
      MarginButton(words.practice, kind: .outlineOnMargin, action: onOpen).layoutPriority(1)
    }
    .padding(EdgeInsets(top: padding - MarginTitle.top, leading: padding, bottom: padding, trailing: padding))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}
