import SwiftUI

/// Takes the place of the options while somebody looks at what was found to be private, before any of it is covered.
public struct HidingBar: View {
  public struct Kind: Identifiable, Equatable, Sendable {
    public var kind: PrivateKind
    public var count: Int
    public var isOn: Bool

    public var id: PrivateKind { kind }

    public init(_ kind: PrivateKind, count: Int, isOn: Bool) {
      self.kind = kind
      self.count = count
      self.isOn = isOn
    }
  }

  private let kinds: [Kind]
  private let chosen: PrivateList.Chosen?
  private let progress: Double?
  private let isGoing: Bool
  private let onKind: (PrivateKind) -> Void
  private let onHide: () -> Void
  private let onCancel: () -> Void
  @Themed private var theme

  /// - Parameters:
  ///   - kinds: With how many details there are of each.
  ///   - chosen: What will be blacked out.
  ///   - progress: How much was looked through so far, or nil when that is done.
  ///   - isGoing: The button was pressed, and it is being blacked out.
  public init(
    kinds: [Kind], chosen: PrivateList.Chosen?, progress: Double?, isGoing: Bool = false,
    onKind: @escaping (PrivateKind) -> Void,
    onHide: @escaping () -> Void, onCancel: @escaping () -> Void
  ) {
    self.kinds = kinds
    self.chosen = chosen
    self.progress = progress
    self.isGoing = isGoing
    self.onKind = onKind
    self.onHide = onHide
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.hiding
    HStack(spacing: 8) {
      if let progress {
        Text(words.reading).font(theme.font(.tool)).foregroundStyle(theme.toolText.color)
        ProgressLine(part: progress)
      } else {
        HStack(spacing: 2) {
          ForEach(kinds) { kind in Chip(kind: kind, hasCount: hasRoomForCounts) { onKind(kind.kind) } }
        }
        let (details, places, isWhole) = (chosen?.details ?? 0, chosen?.places ?? 0, chosen?.isWhole ?? true)
        // It counts what the list in the margin counts.
        let name = isGoing ? words.going : isWhole ? words.hide(details) : words.hidePlaces(places)
        MarginButton(
          isGoing || hasRoomForWhatItCounts ? name : words.hideInShort(isWhole ? details : places), kind: .raised,
          action: onHide
        )
        .accessibilityLabel(name)
        .disabled(places == 0 || isGoing)
      }
      MarginButton(Words.current.margin.cancel, kind: .outlineOnGreen, action: onCancel).disabled(isGoing)
    }
    .animation(theme.animation(.hover), value: kinds)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.title)
  }

  /// In the smallest window all kinds fit beside each other, and all but one with their numbers. With the longest name
  /// among them it is one fewer.
  private var hasRoomForCounts: Bool { kinds.count < (kinds.contains { $0.kind == .tax } ? 7 : 8) }

  /// Whether the button can say of what it is a number. In the smallest window a word more takes the room of one kind.
  private var hasRoomForWhatItCounts: Bool { kinds.count < (kinds.contains { $0.kind == .tax } ? 6 : 7) }

  /// The widest there are, for whoever keeps room for them.
  static var widest: [HidingBar] {
    let all = PrivateKind.allCases
    let withCounts = all.filter { ![.tax, .date, .birth].contains($0) }
    let withMore = withCounts.filter { $0 != .email }
    return [
      all, all.filter { $0 != .tax }, all.filter { $0 != .date && $0 != .phone }, withCounts, withMore,
      [.tax] + withMore.filter { $0 != .name && $0 != .phone },
    ].map { kinds in
      HidingBar(
        kinds: kinds.map { Kind($0, count: 88, isOn: true) },
        chosen: PrivateList.Chosen(details: 888, places: 888, isWhole: true, staying: []), progress: nil,
        onKind: { _ in },
        onHide: {}, onCancel: {})
    }
  }
}

/// One kind, how often it was found, and whether it goes.
private struct Chip: View {
  let kind: HidingBar.Kind
  let hasCount: Bool
  let action: () -> Void
  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let name = Words.current.hiding.kinds(kind.kind)
    let isLit = isHovered || pose.contains(.hovered)
    QuietButton(
      name: "\(name), \(kind.count)", size: CGSize(width: 34, height: 32), corner: Corner.large, isOn: kind.isOn,
      action: action
    ) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(Words.current.hiding.kindsInShort(kind.kind)).font(theme.font(.tool))
        // Quieter by its weight alone. Any paler, and it can't be read on green.
        if hasCount { Text("\(kind.count)").font(theme.font(.second).monospacedDigit()) }
      }
      .foregroundStyle((kind.isOn ? theme.text : isLit ? theme.toolText : theme.softOnRaised).color)
      .fixedSize()
      .padding(.horizontal, 9)
    }
    .fixedSize()
    .onHover { isHovered = $0 }
  }
}

/// How far something is, as a thin line.
private struct ProgressLine: View {
  let part: Double
  @Themed private var theme

  var body: some View {
    Capsule().fill(Palette.line.opacity(0.14).color)
      .overlay(alignment: .leading) {
        GeometryReader { room in
          Capsule().fill(Palette.sage.color).frame(width: max(room.size.width * min(max(part, 0.04), 1), 4))
        }
      }
      .frame(width: 150, height: 4)
      .animation(theme.animation(.hover), value: part)
      .accessibilityHidden(true)
  }
}
