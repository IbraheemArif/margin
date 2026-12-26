import AppKit
import SwiftUI

/// What was found to be private, on the margin in the place of the notes, for as long as somebody looks at it: one line for
/// each detail, however often it stands on the pages. Nothing is covered before the button at its foot is pressed, which
/// comes after the reading.
public struct PrivateList: View {
  /// How much of something will be blacked out.
  public enum Tick: Sendable { case none, some, all }

  /// One kind, with what was found of it.
  public struct Kind: Identifiable, Equatable, Sendable {
    public var kind: PrivateKind
    public var tick: Tick
    public var places: Int
    /// How many of them will be blacked out.
    public var covered: Int
    /// Whether its details can be seen. One that is usually private is always open.
    public var isOpen: Bool
    /// The numbers of its details.
    public var details: Range<Int>

    public var id: PrivateKind { kind }

    public init(_ kind: PrivateKind, tick: Tick, places: Int, covered: Int, isOpen: Bool, details: Range<Int>) {
      (self.kind, self.tick, self.places, self.covered) = (kind, tick, places, covered)
      (self.isOpen, self.details) = (isOpen, details)
    }

    /// It begins closed, and off.
    var canClose: Bool { !kind.isUsuallyPrivate }
  }

  /// A number, or a person, with all the places where it stands.
  public struct Detail: Equatable, Sendable {
    public var words: String
    public var kind: PrivateKind
    public var tick: Tick
    public var places: Int
    public var covered: Int
    /// Which of its places was gone to last, counted from 1.
    public var current: Int?
    /// Its line is the one in hand.
    public var isCurrent: Bool

    public init(
      _ words: String, kind: PrivateKind, tick: Tick, places: Int, covered: Int, current: Int? = nil,
      isCurrent: Bool = false
    ) {
      (self.words, self.kind, self.tick, self.places) = (words, kind, tick, places)
      (self.covered, self.current, self.isCurrent) = (covered, current, isCurrent)
    }
  }

  /// What the head, the button and the line over it say.
  public struct Chosen: Equatable, Sendable {
    public var details: Int
    public var places: Int
    /// No detail is only taken in part.
    public var isWhole: Bool
    public var staying: [Words.Staying]
    /// What a watermark says of it. That stays whatever is ticked.
    public var inWatermark: [Words.Staying]

    public init(
      details: Int, places: Int, isWhole: Bool, staying: [Words.Staying], inWatermark: [Words.Staying] = []
    ) {
      (self.details, self.places, self.isWhole) = (details, places, isWhole)
      (self.staying, self.inWatermark) = (staying, inWatermark)
    }
  }

  public enum Stage: Equatable, Sendable {
    /// - soFar: How many of each kind were found, once it has taken long enough to say so.
    case reading(page: Int, count: Int, part: Double, soFar: [PrivateKind: Int]?)
    case found
    /// - unread: What is said about pages that couldn't be read.
    case nothing(unread: String?)
  }

  /// What can be done with it.
  public struct Actions {
    var tickKind: (PrivateKind) -> Void
    var tickOnly: (PrivateKind) -> Void
    var open: (PrivateKind) -> Void
    var tick: (Int) -> Void
    var show: (Int, _ backwards: Bool) -> Void
    var hide: () -> Void
    var cancel: () -> Void

    /// - Parameters:
    ///   - tickOnly: Takes all of a kind, and nothing else.
    ///   - tick: Leaves all places of a detail as they are, or takes them.
    ///   - show: Brings the next place of a detail into view, or the one before.
    public init(
      tickKind: @escaping (PrivateKind) -> Void, tickOnly: @escaping (PrivateKind) -> Void,
      open: @escaping (PrivateKind) -> Void, tick: @escaping (Int) -> Void,
      show: @escaping (Int, _ backwards: Bool) -> Void, hide: @escaping () -> Void, cancel: @escaping () -> Void
    ) {
      (self.tickKind, self.tickOnly, self.open, self.tick) = (tickKind, tickOnly, open, tick)
      (self.show, self.hide, self.cancel) = (show, hide, cancel)
    }
  }

  private let stage: Stage
  private let kinds: [Kind]
  private let chosen: Chosen
  private let current: Int?
  private let isGoing: Bool
  private let detail: (Int) -> Detail
  private let actions: Actions

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  /// - Parameters:
  ///   - current: The detail of which a place was gone to.
  ///   - isGoing: The button was pressed, and it is being blacked out. Thousands of places take a moment.
  ///   - detail: What stands in a line. It is only asked for those that can be seen.
  public init(
    _ stage: Stage, kinds: [Kind] = [], chosen: Chosen, current: Int? = nil, isGoing: Bool = false,
    detail: @escaping (Int) -> Detail, actions: Actions
  ) {
    (self.stage, self.kinds, self.chosen) = (stage, kinds, chosen)
    (self.current, self.isGoing, self.detail, self.actions) = (current, isGoing, detail, actions)
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      head
      switch stage {
      case .reading(_, _, let part, let soFar):
        MarginProgress(part: part, name: Words.current.hiding.reading)
          .padding(.leading, Measure.noteLeading)
          .padding(.trailing, Measure.noteTrailing + 2)
          .padding(.top, 12)
        // In a low window they don't all fit, and end as softly as the list.
        ScrollView(.vertical) { KindsSoFar(soFar: soFar) }.softEdges()
      case .found:
        PrivateLines(kinds: kinds, canHide: chosen.places > 0, current: current, detail: detail, actions: actions)
      case .nothing: Spacer(minLength: 0)
      }
      foot
    }
    .frame(width: marginWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    .clipShape(.roundedAtRight(Corner.margin))
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.hiding.title)
  }

  private var head: some View {
    let words = Words.current.hiding
    return Group {
      switch stage {
      case .reading(let page, let count, _, _):
        title(words.reading, words.readingPage(page, count), longest: words.readingPage(count, count))
      case .found:
        let all = (details: kinds.reduce(0) { $0 + $1.details.count }, places: kinds.reduce(0) { $0 + $1.places })
        title(
          words.question, words.chosen(chosen.details, chosen.places), longest: words.chosen(all.details, all.places))
      case .nothing(let unread):
        VStack(alignment: .leading, spacing: 5) {
          MarginTitle(title: words.none, detail: "")
          Text(unread ?? words.noneMeans)
            .font(.system(size: 12.5 * theme.textScale))
            .lineSpacing(3)
            .foregroundStyle((unread == nil ? theme.margin.soft : theme.margin.rust).color)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .padding(.leading, Measure.noteLeading)
    .padding(.trailing, Measure.noteTrailing)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  /// It has the lines that the longest of what it can say here needs, so that nothing under it moves for a larger number.
  private func title(_ title: String, _ detail: String, longest: String) -> some View {
    // A little less than there is, because words can be set wider than they measure.
    let room = (marginWidth ?? Measure.margin) - Measure.noteLeading - Measure.noteTrailing - 8
    return MarginTitle(
      title: title, detail: detail,
      lines: max(HeadFit.detailLines(of: longest, theme, room), HeadFit.detailLines(of: detail, theme, room)))
  }

  private var foot: some View {
    let words = Words.current.hiding
    return VStack(alignment: .leading, spacing: 8) {
      if stage == .found {
        // Room for two lines, so that the button stays where it is.
        ViewThatFits(in: .vertical) {
          ForEach(words.stays(chosen.staying, chosen.inWatermark), id: \.self) { text in
            Text(text).fixedSize(horizontal: false, vertical: true)
          }
        }
        .font(SystemFont.font(size: 12 * theme.textScale, weight: 400))
        .lineSpacing(1)
        .foregroundStyle(theme.margin.soft.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: theme.line(33), alignment: .bottomLeading)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
      }
      if case .nothing = stage {
        MarginButton(Words.current.general.done, kind: .outlineOnMargin, fillsWidth: true, action: actions.cancel)
      } else if isWide {
        HStack(spacing: 8) { buttons }
      } else {
        VStack(spacing: 8) { buttons }
      }
    }
    .padding(.leading, Measure.noteLeading)
    .padding(.trailing, Measure.noteTrailing + 2)
    .padding(.top, 10)
    .padding(.bottom, 20)
  }

  /// As in the last look: what somebody came for is wide, and beside it is the way back. Both are there from the beginning,
  /// so that nothing moves once the pages are read.
  @ViewBuilder private var buttons: some View {
    MarginButton(
      title, kind: .deep, size: .large, fillsWidth: true, isClose: true, casts: CastShadow.next, action: actions.hide
    )
    .disabled(chosen.places == 0 || isGoing)
    // What was pressed is always done, and what takes it back is Undo.
    MarginButton(
      Words.current.margin.cancel, kind: .outlineOnMargin, size: .large, fillsWidth: !isWide, isClose: true,
      action: actions.cancel
    )
    .disabled(isGoing)
  }

  private var title: String {
    let words = Words.current.hiding
    return isGoing ? words.going : chosen.isWhole ? words.hide(chosen.details) : words.hidePlaces(chosen.places)
  }

  /// Whether the words of the button leave room for *Cancel* beside it. *Black out 12,345 places* doesn't.
  private var isWide: Bool {
    let type = ControlType.largeButton
    let font = SystemFont.nsFont(size: type.size * theme.textScale, weight: type.weight)
    func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
    let room = (marginWidth ?? Measure.margin) - Measure.noteLeading - Measure.noteTrailing - 2 - 8
    return width(title) + 16 + width(Words.current.margin.cancel) + MarginButton.closePadding * 2 <= room
  }
}

/// While it looks every kind has its line from the beginning, where the list will have the first of them. So the numbers
/// grow, and nothing moves.
private struct KindsSoFar: View {
  let soFar: [PrivateKind: Int]?
  @Themed private var theme
  /// A letter is read before this could be, and nobody wants to see it flash.
  @State private var isShown = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(PrivateKind.allCases, id: \.self) { kind in
        let count = soFar?[kind] ?? 0
        HStack(spacing: 0) {
          Text(Words.current.hiding.kinds(kind))
            .font(SystemFont.font(size: 12.5 * theme.textScale, weight: kind.isUsuallyPrivate ? 600 : 500))
          Spacer(minLength: 8)
          if count > 0 {
            Text(count.formatted()).font(theme.font(.second).monospacedDigit()).foregroundStyle(theme.margin.soft.color)
          }
        }
        .foregroundStyle((count > 0 ? theme.margin.text : theme.margin.soft).color)
        .frame(height: theme.line(PrivateLinesLayout.height))
        .padding(.top, kind == .company ? 12 : 0)
        .accessibilityElement(children: .combine)
      }
    }
    .padding(.leading, Measure.noteLeading)
    .padding(.trailing, Measure.noteTrailing + 2)
    .padding(.top, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
    .opacity(isShown ? 1 : 0)
    .animation(theme.animation(.hover), value: isShown)
    .accessibilityHidden(!isShown)
    .task {
      try? await Task.sleep(for: .milliseconds(300))
      isShown = !Task.isCancelled
    }
  }
}
