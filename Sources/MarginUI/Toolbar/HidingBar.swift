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
  private let covered: Int
  private let progress: Double?
  private let onKind: (PrivateKind) -> Void
  private let onHide: () -> Void
  private let onCancel: () -> Void
  @Themed private var theme

  /// - Parameters:
  ///   - covered: How many places will be blacked out.
  ///   - progress: How much was looked through so far, or nil when that is done.
  public init(
    kinds: [Kind], covered: Int, progress: Double?, onKind: @escaping (PrivateKind) -> Void,
    onHide: @escaping () -> Void, onCancel: @escaping () -> Void
  ) {
    self.kinds = kinds
    self.covered = covered
    self.progress = progress
    self.onKind = onKind
    self.onHide = onHide
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.hiding
    HStack(spacing: 8) {
      if let progress {
        Text(words.looking).font(theme.font(.tool)).foregroundStyle(theme.toolText.color)
        ProgressLine(part: progress)
      } else {
        HStack(spacing: 2) {
          ForEach(kinds) { kind in Chip(kind: kind, hasCount: hasRoomForCounts) { onKind(kind.kind) } }
        }
        MarginButton(words.hide(covered), kind: .raised, action: onHide).disabled(covered == 0)
      }
      MarginButton(Words.current.margin.cancel, kind: .outlineOnGreen, action: onCancel)
    }
    .animation(theme.animation(.hover), value: kinds)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.title)
  }

  /// In the smallest window all kinds fit beside each other, and all but one with their numbers. With the longest name
  /// among them it is one fewer.
  private var hasRoomForCounts: Bool { kinds.count < (kinds.contains { $0.kind == .tax } ? 7 : 8) }

  /// The widest there are, for whoever keeps room for them.
  static var widest: [HidingBar] {
    let all = PrivateKind.allCases
    return [all, all.filter { $0 != .tax }, all.filter { $0 != .date && $0 != .phone }].map { kinds in
      HidingBar(
        kinds: kinds.map { Kind($0, count: 88, isOn: true) }, covered: 888, progress: nil, onKind: { _ in },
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
