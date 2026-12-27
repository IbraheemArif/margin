import SwiftUI

/// How many notes are out of view further up and further down.
///
/// While the pages change their size these are others in nearly every picture. They reach what says them past everything
/// else in the foot, which stays as it is.
struct HiddenCounts: Equatable {
  var above = 0
  var below = 0
  /// Whether one number fades into the next. Not while they run: two that lie over each other can't be read.
  var fades = true
}

extension EnvironmentValues {
  @Entry fileprivate var hiddenCounts = HiddenCounts()
}

/// Counts what is out of view, and goes to it.
struct FootView: View, Equatable {
  let counts: HiddenCounts
  let next: MarginNote?
  /// The page in view, as a note says it.
  let pageInView: String?
  /// See `NoteRow`.
  var isOnTheWay = false
  /// It goes to the nearest one on that side, whichever that is by then.
  let onAbove: () -> Void
  let onBelow: () -> Void
  let onPutBack: (String) -> Void
  let onUse: (String) -> Void
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  /// The closures carry nothing that isn't compared here, and of the numbers only the room they take is.
  nonisolated static func == (a: FootView, b: FootView) -> Bool {
    MainActor.assumeIsolated {
      let isSame = a.next.map { next in b.next.map { next.looks(like: $0) } ?? false } ?? (b.next == nil)
      return isSame && a.digits == b.digits && a.pageInView == b.pageInView && a.isOnTheWay == b.isOnTheWay
    }
  }

  /// How long the numbers are. Nothing is said of none.
  private var digits: [Int] { [counts.above, counts.below].map { $0 > 0 ? String($0).count : 0 } }

  /// Tells the numbers to what says them.
  static func counting(_ foot: FootView) -> some View { foot.equatable().environment(\.hiddenCounts, foot.counts) }

  var body: some View {
    let words = Words.current.margin
    ZStack(alignment: .leading) {
      if let next {
        NoteRow(
          note: called(next), isActive: false, height: theme.line(38), isOnTheWay: isOnTheWay,
          detail: words.further(isOnPageInView(next) ? nil : next.place), onGo: onBelow,
          onButton: { next.isHeld ? onPutBack(next.id) : onUse(next.id) }, onPoint: { _ in }
        )
        .offset(y: -7)
        .transition(.opacity)
      } else if counts.above + counts.below > 0 {
        HStack(spacing: 4) {
          if counts.above > 0 { count(\.above, words.above, .previous, onAbove) }
          if counts.below > 0 { count(\.below, words.below, .next, onBelow) }
        }
        .padding(.leading, Measure.noteLeading - 10)
        .offset(y: 10)
        .transition(.opacity)
      }
    }
    .frame(width: marginWidth, alignment: .leading)
    .frame(maxHeight: .infinity)
    .animation(counts.fades ? theme.animation(.hover) : nil, value: digits)
    // Only the numbers fade into each other. Where they stand changes at once, together with the margin.
    .geometryGroup()
  }

  private func isOnPageInView(_ note: MarginNote) -> Bool { note.place == pageInView }

  /// *This page* is the one in view, so a note about another one can't call it that.
  private func called(_ note: MarginNote) -> MarginNote {
    guard case .offer = note.kind, !isOnPageInView(note) else { return note }
    var note = note
    note.title = Words.current.pages.isCrookedInShort
    return note
  }

  private func count(
    _ side: KeyPath<HiddenCounts, Int>, _ words: @escaping (Int) -> String, _ art: IconArt,
    _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 5) {
        HiddenCount(side: side, words: words)
        Icon(art, size: 14)
      }
      .foregroundStyle(theme.margin.soft.color)
      .padding(.horizontal, 10)
    }
    .buttonStyle(QuietButtonStyle(size: CGSize(width: 60, height: 28), corner: Corner.small, ground: .warm))
    .focusEffectDisabled()
    .onlyForTab()
    .modifier(HiddenCount.Name(side: side, words: words))
  }
}

/// One of the numbers, with its words.
private struct HiddenCount: View {
  let side: KeyPath<HiddenCounts, Int>
  let words: (Int) -> String
  @Environment(\.hiddenCounts) private var counts
  @Themed private var theme

  var body: some View {
    let text = words(counts[keyPath: side])
    // All digits are as wide as a nought, so what stands beside it only hears of another length.
    Text(String(text.map { $0.isNumber ? "0" : $0 })).hidden()
      .overlay(alignment: .leading) {
        Text(text).fixedSize()
          .animation(counts.fades ? theme.animation(.hover) : nil, value: text)
      }
      .font(theme.font(.count).monospacedDigit())
      .accessibilityHidden(true)
  }

  /// What VoiceOver calls the button.
  struct Name: ViewModifier {
    let side: KeyPath<HiddenCounts, Int>
    let words: (Int) -> String
    @Environment(\.hiddenCounts) private var counts

    func body(content: Content) -> some View { content.accessibilityLabel(words(counts[keyPath: side])) }
  }
}
