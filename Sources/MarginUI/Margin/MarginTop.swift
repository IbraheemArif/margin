import AppKit
import SwiftUI

/// Stays at the top while the notes go under it. What to do next stands directly under the two lines that say why.
struct HeadView: View, Equatable {
  let head: MarginHead
  /// The words were pressed.
  let onWords: () -> Void
  /// Opens the contents.
  let onOpen: () -> Void
  let onOffer: (MarginHead.Offer.ID) -> Void
  @State private var isHovered = false
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  /// What it does is the same for every head.
  nonisolated static func == (a: HeadView, b: HeadView) -> Bool { MainActor.assumeIsolated { a.head == b.head } }

  static func height(of head: MarginHead, _ theme: Theme, _ width: CGFloat) -> CGFloat {
    let fit = HeadFit(head, theme, width)
    let lines = MarginTitle.height(
      of: head.detail, titleLines: fit.titleLines, lines: fit.detailLines, theme, width)
    guard !head.offers.isEmpty else { return lines + 8 }
    let note = fit.note == nil ? 0 : Self.overNote + CGFloat(fit.noteLines) * theme.line(MarginTitle.detailLine)
    let quiet = theme.grown(MarginButton.Size.small.height)
    guard head.next != nil else { return lines + 4 + quiet + note }
    return lines + 14 + theme.grown(MarginButton.Size.large.height) + (head.others.isEmpty ? 6 : 4 + quiet) + note
  }

  /// From the button to the note about it.
  private static let overNote: CGFloat = 8

  var body: some View {
    let fit = HeadFit(head, theme, marginWidth ?? Measure.margin)
    VStack(alignment: .leading, spacing: 0) {
      title(
        MarginTitle(
          title: head.title, detail: head.detail, titleLines: fit.titleLines, lines: fit.detailLines,
          isDone: head.isDone))
      if !head.offers.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          if let next = head.next {
            MarginButton(fit.title(of: next), kind: .deep, size: .large, fillsWidth: true, casts: CastShadow.next) {
              onOffer(next.id)
            }
            .onlyForTab()
            .accessibilityLabel(next.title)
          }
          HStack(alignment: .top, spacing: 0) {
            ForEach(head.others) { offer in
              let isLast = offer.id == head.others.last?.id
              // Up to the next one, and down to where the first note may lie.
              let reach = MarginLinkStyle.Reach(
                trailing: isLast ? 0 : 18, isRest: isLast, below: fit.note == nil ? NoteLayout.underHead : 0)
              Button(fit.title(of: offer)) { onOffer(offer.id) }.buttonStyle(MarginLinkStyle(reach: reach))
                .focusEffectDisabled()
                .onlyForTab()
                .accessibilityLabel(offer.title)
                // The last one has what is left of the row.
                .fixedSize(horizontal: !isLast, vertical: false)
            }
          }
          if let note = fit.note {
            Text(note)
              .font(.system(size: MarginTitle.detailSize * theme.textScale))
              .foregroundStyle(theme.margin.soft.color)
              .lineLimit(fit.noteLines)
              .frame(height: CGFloat(fit.noteLines) * theme.line(MarginTitle.detailLine), alignment: .topLeading)
              .padding(.top, Self.overNote - 4)
              .id(note)
              .transition(.opacity)
          }
        }
        .padding(.top, head.next == nil ? 4 : 14)
        // As far from the edge as from the fold, as it looks.
        .padding(.trailing, Measure.noteTrailing)
        .transition(.opacity)
      }
    }
    .padding(.leading, Measure.noteLeading)
    // The cross of what it opens comes to the same place.
    .padding(.trailing, Measure.noteCross - Measure.press / 2)
    .frame(width: marginWidth, alignment: .topLeading)
    .frame(maxHeight: .infinity, alignment: .top)
    // Notes that have gone under the head can't be pressed through it.
    .contentShape(Rectangle())
    .onTapGesture {}
    .animation(theme.animation(.hover), value: head)
    // It lies over the notes, and would be read after them.
    .accessibilityElement(children: .contain)
    .accessibilitySortPriority(1)
  }

  /// The two lines and the sign at their right. The words lead to what they speak of, and only the sign opens the
  /// contents. Where they say which page this is, that is one thing.
  @ViewBuilder private func title(_ words: MarginTitle) -> some View {
    if head.words == .toContents {
      Button(action: onOpen) {
        HStack(alignment: .top, spacing: 4) {
          words
          Spacer(minLength: 0)
          sign
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(MarginPlainStyle(corner: Corner.small))
      .focusEffectDisabled()
      .onlyForTab()
      .onHover { isHovered = $0 }
      .help(Words.current.index.open)
      .accessibilityElement(children: .combine)
      .accessibilityHint(Words.current.index.open)
      .accessibilityAddTraits([.isHeader, .updatesFrequently])
    } else {
      HStack(alignment: .top, spacing: 4) {
        if head.words == .toNext {
          Button(action: onWords) {
            words.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }
          .buttonStyle(MarginPlainStyle(corner: Corner.small))
          .focusEffectDisabled()
          .onlyForTab()
          .accessibilityElement(children: .combine)
          .accessibilityHint(Words.current.margin.goHint)
          .accessibilityAddTraits([.isHeader, .updatesFrequently])
        } else {
          words.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits([.isHeader, .updatesFrequently])
        }
        Button(action: onOpen) { sign.contentShape(Rectangle()) }
          .buttonStyle(MarginPlainStyle(corner: Corner.small))
          .focusEffectDisabled()
          .onlyForTab()
          .onHover { isHovered = $0 }
          .help(Words.current.index.open)
          .accessibilityLabel(Words.current.index.open)
      }
    }
  }

  private var sign: some View {
    Image(systemName: "list.bullet")
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle((isHovered ? theme.margin.text : theme.margin.soft).color)
      .frame(width: 28, height: 28)
      .padding(.top, MarginTitle.top)
  }
}

/// The tick beside *Ready to send*, as somebody draws it who is done. It is drawn once, when that happens.
private struct DoneTick: View {
  /// It was so already when the margin was opened.
  let isDrawn: Bool
  @Themed private var theme
  @State private var drawn: CGFloat = 0

  static let width: CGFloat = 18

  var body: some View {
    Line()
      .trim(from: 0, to: isDrawn || theme.reducesMotion ? 1 : drawn)
      .stroke(theme.margin.link.color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
      .frame(width: Self.width, height: 15)
      .accessibilityHidden(true)
      .onAppear { withAnimation(.easeInOut(duration: 0.32)) { drawn = 1 } }
  }

  /// A short stroke down and a long one up, neither of them quite straight.
  private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
      func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
      }
      var path = Path()
      path.move(to: at(0.03, 0.56))
      path.addQuadCurve(to: at(0.34, 0.97), control: at(0.22, 0.7))
      path.addCurve(to: at(0.98, 0.03), control1: at(0.46, 0.66), control2: at(0.7, 0.26))
      return path
    }
  }
}

/// Which words of the head have room in a margin, and how many lines they take. The names of people who sign come from the
/// page and can be long.
@MainActor
struct HeadFit {
  /// The title takes a second line before it gets much smaller, as with larger text.
  let titleLines: Int
  let detailLines: Int
  let note: String?
  let noteLines: Int
  /// The offers that have no room for all of their title.
  private let short: Set<MarginHead.Offer.ID>

  private static let mostLines = 3

  init(_ head: MarginHead, _ theme: Theme, _ width: CGFloat) {
    let inside = width - Measure.noteLeading - (Measure.noteCross - Measure.press / 2)
    // Beside the sign that opens the list.
    let besideSign = inside - Measure.press - 4
    let words = NSFont.systemFont(ofSize: MarginTitle.detailSize * theme.textScale)
    detailLines = Self.detailLines(of: head.detail, theme, besideSign)
    let title = DisplayFont.font(size: MarginTitle.size(theme, width))
    // The letters stand closer together than the font has them.
    let closer = CGFloat(head.title.count) * title.pointSize * DisplayType.margin.tracking
    titleLines = (Self.width(of: head.title, title) + closer) * MarginTitle.smallestTitle > besideSign ? 2 : 1

    let room = inside - Measure.noteTrailing
    let type = ControlType.largeButton
    let button = SystemFont.nsFont(size: type.size * theme.textScale, weight: type.weight)
    let short = Set(
      head.offers.filter { offer in
        offer.shorter != nil
          && Self.width(of: offer.title, button) > room - (offer.isQuiet ? 0 : 2 * MarginButton.Size.large.padding)
      }.map(\.id))
    self.short = short
    let note = head.offers.first { short.contains($0.id) }?.shorter?.note ?? head.note
    self.note = note
    noteLines = note.map { Self.lines(of: $0, words, room) } ?? 0
  }

  /// How many lines the soft words under a title take in this room.
  static func detailLines(of detail: String, _ theme: Theme, _ room: CGFloat) -> Int {
    let words = NSFont.systemFont(ofSize: MarginTitle.detailSize * theme.textScale)
    return width(of: detail, words) * MarginTitle.smallest > room ? lines(of: detail, words, room) : 1
  }

  func title(of offer: MarginHead.Offer) -> String {
    short.contains(offer.id) ? offer.shorter?.title ?? offer.title : offer.title
  }

  private struct Key: Hashable {
    var text: String
    var size: CGFloat
    /// Of the room. Nil for all of it in one line.
    var width: CGFloat?
    var font: String
  }
  /// The margin asks with each frame while somebody scrolls.
  private static var known: [Key: CGFloat] = [:]

  private static func width(of text: String, _ font: NSFont) -> CGFloat {
    measured(Key(text: text, size: font.pointSize, font: font.fontName)) {
      (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
  }

  private static func lines(of text: String, _ font: NSFont, _ width: CGFloat) -> Int {
    let height = measured(Key(text: text, size: font.pointSize, width: width, font: font.fontName)) {
      (text as NSString).boundingRect(
        with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
        attributes: [.font: font]
      ).height
    }
    let line = font.ascender - font.descender + font.leading
    return min(max(Int((height / line).rounded()), 1), mostLines)
  }

  private static func measured(_ key: Key, _ measure: () -> CGFloat) -> CGFloat {
    if let known = known[key] { return known }
    if known.count > 200 { known = [:] }
    let length = measure()
    known[key] = length
    return length
  }
}

/// The line of serif at the top of the margin that says how things stand, and the soft one under it.
struct MarginTitle: View {
  let title: String
  let detail: String
  var titleLines = 1
  /// How many the soft one takes.
  var lines = 1
  var isDone = false
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
  /// What it said when it was made isn't news.
  @State private var hadToDo = false

  /// Over the line.
  static let top: CGFloat = 20

  /// In a large window it grows more than the words under it.
  private static func scale(_ width: CGFloat) -> CGFloat {
    width > Measure.margin ? 36 / DisplayType.margin.size / Theme(textScale: Theme.marginScale(width)).displayScale : 1
  }

  static let detailSize: CGFloat = 12.5
  static let detailLine: CGFloat = 18
  /// A few letters too many only make it a little smaller.
  static let smallest: CGFloat = 0.85

  static let smallestTitle: CGFloat = 0.76

  /// Of the letters of the title.
  static func size(_ theme: Theme, _ width: CGFloat) -> CGFloat {
    DisplayType.margin.size * theme.displayScale * scale(width)
  }

  static func height(
    of detail: String, titleLines: Int = 1, lines: Int = 1, _ theme: Theme, _ width: CGFloat
  ) -> CGFloat {
    return top + DisplayLine.height(.margin, size: size(theme, width), lines: titleLines)
      + (detail.isEmpty ? 0 : 5 + CGFloat(lines) * theme.line(detailLine))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 9) {
        DisplayLine(title, type: .margin, scale: Self.scale(marginWidth ?? Measure.margin), lines: titleLines)
          .foregroundStyle(theme.margin.text.color)
          .id(title)
          .transition(.opacity)
        if isDone { DoneTick(isDrawn: !hadToDo) }
      }
      if !detail.isEmpty {
        Text(detail)
          .font(.system(size: Self.detailSize * theme.textScale))
          .foregroundStyle(theme.margin.soft.color)
          .lineLimit(lines)
          .minimumScaleFactor(Self.smallest)
          .frame(height: CGFloat(lines) * theme.line(Self.detailLine), alignment: .topLeading)
          .id(detail)
          .transition(.opacity)
      }
    }
    .padding(.top, Self.top)
    .onChange(of: isDone, initial: true) { if !$1 { hadToDo = true } }
  }
}
