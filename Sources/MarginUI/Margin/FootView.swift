import SwiftUI

/// Counts what is out of view, and goes to it.
struct FootView: View {
  let above: Int
  let below: Int
  let next: MarginNote?
  let onAbove: () -> Void
  let onBelow: () -> Void
  let onPutBack: (String) -> Void
  let onUse: (String) -> Void
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  var body: some View {
    let words = Words.current.margin
    ZStack(alignment: .leading) {
      if let next {
        NoteRow(
          note: next, isActive: false, height: theme.line(38), detail: words.further(next.place), onGo: onBelow,
          onButton: { next.isHeld ? onPutBack(next.id) : onUse(next.id) }, onPoint: { _ in }
        )
        .offset(y: -7)
        .transition(.opacity)
      } else if above + below > 0 {
        HStack(spacing: 4) {
          if above > 0 { count(words.above(above), .previous, onAbove) }
          if below > 0 { count(words.below(below), .next, onBelow) }
        }
        .padding(.leading, Measure.noteLeading - 10)
        .offset(y: 10)
        .transition(.opacity)
      }
    }
    .frame(width: marginWidth, alignment: .leading)
    .frame(maxHeight: .infinity)
    .animation(theme.animation(.hover), value: [above, below])
  }

  private func count(_ text: String, _ art: IconArt, _ action: @escaping () -> Void) -> some View {
    QuietButton(name: text, help: "", size: CGSize(width: 60, height: 28), ground: .warm, action: action) {
      HStack(spacing: 5) {
        Text(text)
          .font(theme.font(.count).monospacedDigit())
        Icon(art, size: 14)
      }
      .foregroundStyle(theme.margin.soft.color)
      .padding(.horizontal, 10)
    }
  }
}
