import SwiftUI
import UniformTypeIdentifiers

/// A document that was open before, as its own first page.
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

/// The window before anything is open. A file can be dropped anywhere on it.
public struct EmptyWindow: View {
  private let recents: [RecentDocument]
  private let offersPractice: Bool
  private let accepts: [UTType]
  private let onOpen: () -> Void
  private let onPractice: () -> Void
  private let onOpenRecent: (RecentDocument.ID) -> Void
  private let onDrop: ([NSItemProvider]) -> Bool

  @Themed private var theme
  @State private var isTarget: Bool

  /// - Parameters:
  ///   - recents: The last one opened first. Three are shown.
  ///   - accepts: The kinds of file that can be dropped.
  ///   - offersPractice: The made-up form is offered as long as there are no recent documents, and only if that is known.
  ///   - onPractice: Opens it.
  ///   - onDrop: Return false to refuse.
  public init(
    recents: [RecentDocument], offersPractice: Bool = true, accepts: [UTType], onOpen: @escaping () -> Void,
    onPractice: @escaping () -> Void,
    onOpenRecent: @escaping (RecentDocument.ID) -> Void, onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.init(
      recents: recents, offersPractice: offersPractice, accepts: accepts, isTarget: false, onOpen: onOpen,
      onPractice: onPractice,
      onOpenRecent: onOpenRecent, onDrop: onDrop)
  }

  /// Can start as if a file were held over it, for the gallery.
  package init(
    recents: [RecentDocument], offersPractice: Bool = true, accepts: [UTType], isTarget: Bool,
    onOpen: @escaping () -> Void,
    onPractice: @escaping () -> Void, onOpenRecent: @escaping (RecentDocument.ID) -> Void,
    onDrop: @escaping ([NSItemProvider]) -> Bool
  ) {
    self.recents = Array(recents.prefix(3))
    self.offersPractice = offersPractice && recents.isEmpty
    self.accepts = accepts
    self.onOpen = onOpen
    self.onPractice = onPractice
    self.onOpenRecent = onOpenRecent
    self.onDrop = onDrop
    _isTarget = State(initialValue: isTarget)
  }

  public var body: some View {
    let words = Words.current.empty
    GeometryReader { proxy in
      let layout = EmptyLayout(
        size: proxy.size, aspects: recents.isEmpty ? [792.0 / 612] : recents.map(\.aspect))
      ZStack(alignment: .topLeading) {
        Color.clear
        opening(layout)
          .offset(x: layout.headline.x, y: layout.headline.y)
        if recents.isEmpty {
          PaperPlace(isTarget: isTarget)
            .frame(width: layout.papers[0].width, height: layout.papers[0].height)
            .offset(x: layout.papers[0].minX, y: layout.papers[0].minY)
        } else {
          // All shadows first: one paper's shadow must not fall on the next.
          ForEach(Array(layout.papers.enumerated()), id: \.offset) { _, frame in
            Color.white
              .frame(width: frame.width, height: frame.height)
              .casting(CastShadow.recent)
              .offset(x: frame.minX, y: frame.minY)
              .accessibilityHidden(true)
          }
          ZStack(alignment: .topLeading) {
            ForEach(Array(zip(recents, layout.papers)), id: \.0.id) { recent, frame in
              RecentPaper(recent: recent, width: frame.width, height: frame.height) { onOpenRecent(recent.id) }
                .offset(x: frame.minX, y: frame.minY)
            }
          }
          .accessibilityElement(children: .contain)
          .accessibilityLabel(words.recents)
        }
      }
    }
    .background { DropFrame(isFilled: true).opacity(isTarget ? 1 : 0) }
    .overlay { DropFrame(isFilled: false).opacity(isTarget ? 1 : 0) }
    .contentShape(Rectangle())
    .onDrop(of: accepts, isTargeted: $isTarget) { onDrop($0) }
    .animation(theme.animation(.hover), value: isTarget)
    .environment(\.colorScheme, .dark)
  }

  private func opening(_ layout: EmptyLayout) -> some View {
    let words = Words.current.empty
    return VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(words.headline, id: \.self) { line in
          DisplayLine(line, type: .empty, scale: layout.scale)
        }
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
      .frame(width: layout.textWidth, alignment: .leading)
      .padding(.top, max(21, (26 * layout.scale).rounded()))
      .padding(.leading, 4 * layout.scale)
      HStack(spacing: 0) {
        OpenButton(title: words.open, action: onOpen)
        Text(words.openKey)
          .font(.system(size: 13 * theme.textScale))
          .foregroundStyle(theme.faint.color)
          .padding(.leading, 27)
          .accessibilityHidden(true)
      }
      .padding(.top, max(20, (30 * layout.scale).rounded()))
      .padding(.leading, 4 * layout.scale)
      .opacity(isTarget ? 0.4 : 1)
      if offersPractice {
        Button(words.practice, action: onPractice)
          .buttonStyle(QuietLineStyle())
          .focusEffectDisabled()
          .padding(.top, 22 - theme.roomAroundLine)
          .padding(.leading, 4 * layout.scale)
          .opacity(isTarget ? 0.4 : 1)
          .transition(.opacity)
      }
    }
    .animation(theme.animation(.hover), value: offersPractice)
  }

  private func paragraph(_ text: String) -> some View {
    Text(text)
      .font(theme.font(.lead))
      .foregroundStyle(theme.soft.color)
      .lineSpacing(4.5)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// The one large cream button. Everything else in the window is quieter.
private struct OpenButton: View {
  let title: String
  let action: () -> Void

  var body: some View {
    MarginButton(
      title, kind: .cream, size: .opening, key: .main, casts: [CastShadow(y: 6, blur: 18, strength: 0.45)],
      action: action)
  }
}

extension Theme {
  /// What a line of words needs over and under it, so that it is high enough to hit.
  fileprivate var roomAroundLine: CGFloat { max(0, (Measure.hit - line(16)) / 2) }
}

/// A line of words that can be pressed, and has no ground of its own.
private struct QuietLineStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    QuietLineFace(label: configuration.label, isPressed: configuration.isPressed)
  }
}

private struct QuietLineFace<Label: View>: View {
  let label: Label
  let isPressed: Bool

  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let pressed = isPressed || pose.contains(.pressed)
    let hovered = isHovered || pose.contains(.hovered)
    label
      .font(.system(size: 13 * theme.textScale))
      .foregroundStyle((pressed ? theme.faint : hovered ? theme.text : theme.soft).color)
      .lineLimit(1)
      .fixedSize()
      .frame(height: theme.line(16))
      .focusRing(isFocused || pose.contains(.focused), corner: Corner.small, on: .green)
      // Room of its own, because a button doesn't answer beyond its frame.
      .padding(.vertical, theme.roomAroundLine)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: hovered)
      .animation(pressed ? nil : theme.animation(.press), value: pressed)
  }
}

private struct RecentPaper: View {
  let recent: RecentDocument
  let width: CGFloat
  let height: CGFloat
  let action: () -> Void

  @Themed private var theme

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 1) {
        PagePicture(
          image: recent.image,
          whole: PageShape.whole(recent.aspect, filling: CGSize(width: width, height: height))
        )
        .frame(width: width, height: height)
        .padding(.bottom, 12)
        Text(recent.name)
          .font(theme.font(.tool))
          .foregroundStyle(theme.text.color)
          .lineLimit(1)
          .truncationMode(.middle)
        Text(recent.status)
          .font(theme.font(.second))
          .foregroundStyle(theme.faint.color)
          .lineLimit(1)
      }
      .frame(width: width, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(RecentStyle(width: width, height: height))
    .focusEffectDisabled()
    .help(recent.name)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(recent.name)
    .accessibilityValue(recent.status)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { action() }
  }
}

private struct RecentStyle: ButtonStyle {
  let width: CGFloat
  let height: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    RecentFace(label: configuration.label, isPressed: configuration.isPressed, width: width, height: height)
  }
}

private struct RecentFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let width: CGFloat
  let height: CGFloat

  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let hovered = isHovered || pose.contains(.hovered)
    let focused = isFocused || pose.contains(.focused)
    label
      .overlay(alignment: .top) {
        Palette.shade.opacity(isPressed ? 0.12 : 0).color
          .frame(width: width, height: height)
          .overlay {
            Rectangle()
              .inset(by: -(Measure.focusDistance + Measure.focusWidth))
              .strokeBorder(Palette.sage.color, lineWidth: Measure.focusWidth)
              .opacity(focused ? 1 : hovered ? 0.45 : 0)
          }
          .allowsHitTesting(false)
      }
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: hovered)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
  }
}

/// Where the first paper will lie: its shape let into the desk, so the window is composed before anything is in it.
private struct PaperPlace: View {
  let isTarget: Bool
  @Themed private var theme

  var body: some View {
    Rectangle()
      .fill(Palette.shade.opacity(isTarget ? 0.1 : 0.17).color)
      .overlay(alignment: .top) {
        // Light falls from above, so the upper edge of a hollow is dark and the lower one is lit.
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.34), startPoint: .top, endPoint: .bottom)
          .frame(height: 16)
      }
      .overlay(alignment: .leading) {
        LinearGradient(gradient: .falloff(Palette.shade, strength: 0.16), startPoint: .leading, endPoint: .trailing)
          .frame(width: 10)
      }
      .overlay(alignment: .bottom) { Palette.line.opacity(0.16).color.frame(height: 1).offset(y: 1) }
      .overlay {
        Rectangle()
          .strokeBorder(
            (isTarget ? Palette.sage.opacity(0.9) : Palette.line.opacity(theme.increasesContrast ? 0.4 : 0.07)).color)
      }
      .accessibilityHidden(true)
  }
}

/// A calm line round the whole window while a file is held over it.
private struct DropFrame: View {
  /// The light goes behind the papers, so they stay as bright as they are, and the line in front.
  let isFilled: Bool

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.tool)
    Group {
      if isFilled {
        shape.fill(Palette.sage.opacity(0.07).color)
      } else {
        shape.strokeBorder(Palette.sage.color, lineWidth: 2)
      }
    }
    .padding(10)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
