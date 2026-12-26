import SwiftUI
import UniformTypeIdentifiers

/// What can be done with a document that was open before, beside opening it.
@MainActor
public final class RecentCommands {
  /// It came into view, and its picture may have to be read.
  let onLook: (RecentDocument.ID) -> Void
  let onShow: (RecentDocument.ID) -> Void
  let onForget: (RecentDocument.ID) -> Void

  public init(
    onLook: @escaping (RecentDocument.ID) -> Void, onShow: @escaping (RecentDocument.ID) -> Void,
    onForget: @escaping (RecentDocument.ID) -> Void
  ) {
    (self.onLook, self.onShow, self.onForget) = (onLook, onShow, onForget)
  }
}

/// A document that was open before.
public struct RecentDocument: Identifiable, Equatable {
  public let id: String
  public var name: String
  /// How it stands: *One thing left*.
  public var status: String
  public var image: Image?
  /// Height divided by width of its first page.
  public var aspect: CGFloat
  /// Its file is gone, or on a disk that isn't connected.
  public var isMissing: Bool
  public var commands: RecentCommands?

  public init(
    id: String, name: String, status: String, image: Image?, aspect: CGFloat = 792 / 612, isMissing: Bool = false
  ) {
    self.id = id
    self.name = name
    self.status = status
    self.image = image
    self.aspect = aspect
    self.isMissing = isMissing
  }

  public static func == (one: Self, other: Self) -> Bool {
    one.id == other.id && one.name == other.name && one.status == other.status && one.image == other.image
      && one.aspect == other.aspect && one.isMissing == other.isMissing && one.commands === other.commands
  }
}

/// The window before anything is open: a folder that lies open. At the left is what to do, and at the right what there is
/// to go on with. A file can be dropped anywhere on the window.
public struct EmptyWindow: View {
  /// What was saved can't be opened just now. It is said where it would be.
  public struct Trouble {
    let title: String
    let detail: String
    let button: String?
    let isMain: Bool
    let isTried: Bool
    let action: () -> Void

    /// - Parameters:
    ///   - detail: Each line is a paragraph.
    ///   - isMain: The button makes it good, and doesn't only ask something else.
    ///   - isTried: It was pressed, and nothing has come of it yet.
    public init(
      title: String, detail: String, button: String?, isMain: Bool, isTried: Bool = false,
      action: @escaping () -> Void
    ) {
      (self.title, self.detail, self.button) = (title, detail, button)
      (self.isMain, self.isTried, self.action) = (isMain, isTried, action)
    }
  }

  private let recents: [RecentDocument]
  private let offersPractice: Bool
  private let practicePicture: Image?
  private let accepts: [UTType]
  private let opening: String?
  private let trouble: Trouble?
  private let onOpen: () -> Void
  private let onPractice: () -> Void
  private let onOpenRecent: (RecentDocument.ID) -> Void
  private let onCancel: () -> Void
  private let onDrop: ([NSItemProvider]) -> Bool

  @Themed private var theme
  @State private var isTarget: Bool

  /// - Parameters:
  ///   - recents: The last one opened first.
  ///   - accepts: The kinds of file that can be dropped.
  ///   - offersPractice: The practice form is offered as long as there are fewer than three recent documents, and only if
  ///     that is known.
  ///   - opening: The name of a file that is being read for longer than anybody would notice.
  ///   - practicePicture: What it looks like.
  ///   - onPractice: Opens it.
  ///   - onCancel: Stops reading the file.
  ///   - onDrop: Return false to refuse.
  public init(
    recents: [RecentDocument], offersPractice: Bool = true, practicePicture: Image? = nil, accepts: [UTType],
    opening: String? = nil, trouble: Trouble? = nil, onOpen: @escaping () -> Void, onPractice: @escaping () -> Void,
    onOpenRecent: @escaping (RecentDocument.ID) -> Void, onCancel: @escaping () -> Void = {},
    onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.init(
      recents: recents, offersPractice: offersPractice, practicePicture: practicePicture, accepts: accepts,
      isTarget: false, opening: opening, trouble: trouble, onOpen: onOpen, onPractice: onPractice,
      onOpenRecent: onOpenRecent, onCancel: onCancel, onDrop: onDrop)
  }

  /// Can start as if a file were held over it, for the gallery.
  package init(
    recents: [RecentDocument], offersPractice: Bool = true, practicePicture: Image? = nil, accepts: [UTType],
    isTarget: Bool, opening: String? = nil, trouble: Trouble? = nil, onOpen: @escaping () -> Void,
    onPractice: @escaping () -> Void, onOpenRecent: @escaping (RecentDocument.ID) -> Void,
    onCancel: @escaping () -> Void = {}, onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.recents = recents
    self.offersPractice = offersPractice && recents.count < 3
    self.practicePicture = practicePicture
    self.accepts = accepts
    self.opening = opening
    self.trouble = trouble
    self.onOpen = onOpen
    self.onPractice = onPractice
    self.onOpenRecent = onOpenRecent
    self.onCancel = onCancel
    self.onDrop = onDrop
    _isTarget = State(initialValue: isTarget)
  }

  public var body: some View {
    GeometryReader { proxy in
      let layout = FolderLayout(in: proxy.size)
      HStack(spacing: 0) {
        OpeningLeaf(layout: layout, isTarget: isTarget, opening: opening, onOpen: onOpen, onCancel: onCancel)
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
      VStack(alignment: .leading, spacing: 0) {
        if let trouble { TroubleNotice(trouble: trouble, padding: layout.padding).transition(.opacity) }
        if !recents.isEmpty {
          RecentList(
            recents: recents, padding: layout.padding, height: trouble == nil ? layout.frame.height : 0,
            onOpen: onOpenRecent, onPractice: offersPractice && trouble == nil ? onPractice : nil
          )
          .transition(.opacity)
        } else if offersPractice, trouble == nil {
          PracticeOffer(picture: practicePicture, padding: layout.padding, onOpen: onPractice).transition(.opacity)
        }
      }
      .opacity(isTarget || opening != nil ? 0.4 : 1)
      .allowsHitTesting(opening == nil)
    }
    .clipShape(.roundedAtRight(Corner.margin))
    .environment(\.colorScheme, .light)
    .animation(theme.animation(.hover), value: recents.isEmpty)
    .animation(theme.animation(.hover), value: offersPractice)
    .animation(theme.animation(.hover), value: trouble == nil)
    .animation(theme.animation(.hover), value: opening)
  }
}

/// The green leaf: the question, and the one large cream button. Everything else in the window is quieter.
private struct OpeningLeaf: View {
  let layout: FolderLayout
  let isTarget: Bool
  let opening: String?
  let onOpen: () -> Void
  let onCancel: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.empty
    let isWaiting = opening != nil && !isTarget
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
        paragraph(words.explanation).opacity(isTarget || isWaiting ? 0 : 1).accessibilityHidden(isTarget || isWaiting)
        paragraph(words.drop).opacity(isTarget ? 1 : 0).accessibilityHidden(!isTarget)
        if let opening, isWaiting {
          paragraph(words.opening(opening) + "…").lineLimit(1).truncationMode(.middle).help(opening)
        }
      }
      .frame(maxWidth: 400, alignment: .leading)
      .overlay(alignment: .bottomLeading) {
        // In the space over the button, which stays where it is.
        if isWaiting { ProgressTrack(part: nil).frame(width: 240).offset(y: 15).transition(.opacity) }
      }
      .padding(.top, (26 * layout.headline).rounded())
      HStack(spacing: 0) {
        if isWaiting {
          MarginButton(Words.current.general.cancel, kind: .outlineOnGreen, size: .opening, action: onCancel)
        } else {
          MarginButton(
            words.open, kind: .cream, size: .opening, key: .main, casts: [CastShadow(y: 6, blur: 18, strength: 0.45)],
            action: onOpen)
          Text(words.openKey)
            .font(.system(size: 13 * theme.textScale))
            .foregroundStyle(theme.soft.color)
            .padding(.leading, 18)
            .accessibilityHidden(true)
        }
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
  /// Of the whole leaf, or nothing if something else is on it.
  let height: CGFloat
  let onOpen: (RecentDocument.ID) -> Void
  /// Nil if the practice form isn't offered.
  let onPractice: (() -> Void)?

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  /// Whether all of them have room with the larger pictures.
  private var isRoomy: Bool {
    let width = marginWidth ?? Measure.margin
    let head = padding - MarginTitle.top + MarginTitle.height(of: "", theme, width) + 10
    let rows = CGFloat(recents.count) * RecentRow.height(isLarge: true)
    return head + 8 + rows + (onPractice == nil ? 0 : 58) + 18 <= height
  }

  var body: some View {
    let words = Words.current.empty
    let isRoomy = isRoomy
    VStack(alignment: .leading, spacing: 0) {
      MarginTitle(title: words.recents, detail: "")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .padding(EdgeInsets(top: padding - MarginTitle.top, leading: padding, bottom: 10, trailing: padding))
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          // Only those in view, because their pictures are read then.
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(recents) { recent in
              RecentRow(recent: recent, side: padding - RecentRow.room, isRoomy: isRoomy) {
                onOpen(recent.id)
              } onFocus: {
                proxy.scrollTo(recent.id)
              }
              .id(recent.id)
            }
            if let onPractice {
              Button(words.practice, action: onPractice)
                .buttonStyle(MarginLinkStyle(padding: 8))
                .focusEffectDisabled()
                .padding(.leading, padding - 8)
                .padding(.top, 14)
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
  let isRoomy: Bool
  let action: () -> Void
  let onFocus: () -> Void

  /// The light under the pointer reaches a little further than what is in the row.
  static let room: CGFloat = 12
  private static let picture = CGSize(width: 44, height: 57)
  private static let larger: CGFloat = 1.36
  private static let more: CGFloat = 28

  /// Words are never as high as the picture.
  static func height(isLarge: Bool) -> CGFloat { (picture.height * (isLarge ? larger : 1)).rounded() + 22 }

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
  @State private var list = MenuAnchor()

  var body: some View {
    let words = Words.current.empty
    let status = recent.isMissing ? words.cannotBeFound : recent.status
    let scale = isRoomy || Theme.marginScale(marginWidth ?? 0) > 1 ? Self.larger : 1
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
          Text(status)
            .font(theme.font(.second))
            .foregroundStyle((recent.isMissing ? theme.margin.rust : theme.margin.soft).color)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      .padding(.leading, Self.room)
      .padding(.trailing, recent.commands == nil ? Self.room : Self.room + Self.more)
      .padding(.vertical, 11)
      .contentShape(Rectangle())
    }
    .buttonStyle(RecentRowStyle(onFocus: onFocus))
    .focusEffectDisabled()
    .help(recent.name)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(recent.name)
    .accessibilityValue(status)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { action() }
    .overlay(alignment: .trailing) {
      if recent.commands != nil {
        QuietButton(
          name: words.more(recent.name), size: CGSize(width: Self.more, height: Self.more), ground: .warm,
          action: { list.show(items) }
        ) {
          Icon(.more, size: 16).foregroundStyle(theme.margin.soft.color)
        }
        .background { MenuAnchorView(anchor: list) }
        // The dots end where the words of the other rows would.
        .padding(.trailing, Self.room - (Self.more - 16) / 2)
      }
    }
    .contextMenu {
      if let commands = recent.commands {
        Button(words.openRecent, action: action)
        if !recent.isMissing { Button(words.showInFinder) { commands.onShow(recent.id) } }
        Divider()
        Button(words.forgetRecent) { commands.onForget(recent.id) }
      }
    }
    .padding(.horizontal, side)
    .onAppear { recent.commands?.onLook(recent.id) }
    // It was let go of, because others came into view.
    .onChange(of: recent.image == nil) { if $1 { recent.commands?.onLook(recent.id) } }
  }

  private var items: [MenuAnchor.Item] {
    let words = Words.current.empty
    let show = MenuAnchor.Item.choice(words.showInFinder, isOn: false) { recent.commands?.onShow(recent.id) }
    return [.choice(words.openRecent, isOn: false, action)] + (recent.isMissing ? [] : [show])
      + [.divider, .choice(words.forgetRecent, isOn: false) { recent.commands?.onForget(recent.id) }]
  }
}

/// The work is there and can't be opened. In the most frightening moment that is the first thing to know.
private struct TroubleNotice: View {
  let trouble: EmptyWindow.Trouble
  let padding: CGFloat
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      MarginTitle(title: trouble.title, detail: "").accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 10) {
        ForEach(trouble.detail.components(separatedBy: "\n"), id: \.self) { line in
          Text(line)
            .font(theme.font(.body))
            .foregroundStyle(theme.margin.soft.color)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.top, 10)
      if let button = trouble.button {
        MarginButton(button, kind: trouble.isMain ? .deep : .outlineOnMargin, action: trouble.action)
          .disabled(trouble.isTried)
          .padding(.top, 24)
      }
    }
    .frame(maxWidth: 400, alignment: .leading)
    .padding(EdgeInsets(top: padding - MarginTitle.top, leading: padding, bottom: 0, trailing: padding))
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

/// For somebody new: the practice form, as the sheet of paper that it is.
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
