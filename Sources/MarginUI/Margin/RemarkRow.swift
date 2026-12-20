import AppKit
import SwiftUI

/// What the person has marked or written: quieter than what waits for them, and without an arrow.
struct RemarkRow: View, Equatable {
  let note: MarginNote
  let isActive: Bool
  let height: CGFloat
  let onGo: () -> Void
  /// Begins to write beside it, or to change what is there.
  let onWrite: () -> Void
  let onType: (String) -> Void
  let onDone: () -> Void
  let onDelete: () -> Void
  let onHighlight: () -> Void
  let onEdit: () -> Void
  let onPoint: (Bool) -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isPointedAt = false

  nonisolated static func == (a: RemarkRow, b: RemarkRow) -> Bool {
    MainActor.assumeIsolated { a.note == b.note && a.isActive == b.isActive && a.height == b.height }
  }

  private static let quoteSize: CGFloat = 12.5
  private static let remarkSize: CGFloat = 13.5
  private static let mostLines = 14

  var body: some View {
    let words = Words.current.remarks
    content(words)
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Self.trailing(isPlainQuote: isPlainQuote))
      .frame(width: Measure.margin, height: height, alignment: .topLeading)
      .overlay(alignment: .leading) {
        if hasQuote {
          Capsule().fill(Swatch.yellow.tint.opacity(0.85).color).frame(width: 3).padding(.vertical, 2)
            .padding(.leading, Measure.noteLeading - 11).accessibilityHidden(true)
        }
      }
      .contentShape(Rectangle())
      .overlay(alignment: .topTrailing) { buttons(words) }
      .onHover {
        isPointedAt = $0
        onPoint($0)
      }
      .animation(theme.animation(.hover), value: isHovered)
      .accessibilityElement(children: .contain)
  }

  private var isHovered: Bool { isPointedAt || pose.contains(.hovered) }

  /// Highlighted words that nothing is written about yet.
  private var isPlainQuote: Bool {
    if case .marked(.some, nil) = note.kind { true } else { false }
  }

  /// The room for the cross is always kept, and before it that for the pencil, so that nothing lies on the words or
  /// moves them when the pointer comes.
  private static func trailing(isPlainQuote: Bool) -> CGFloat {
    Measure.noteCrossRoom + (isPlainQuote ? Measure.press : 0)
  }

  /// Level with the first line.
  @ViewBuilder private func buttons(_ words: Words.Remarks) -> some View {
    switch note.kind {
    case .offer: NoteCross(name: Words.current.margin.ignore, what: note.title, action: onDelete)
    case .marked where isHovered:
      HStack(spacing: 0) {
        if isPlainQuote {
          Button(action: onWrite) {
            Image(systemName: "square.and.pencil")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(theme.softOnMargin.color)
              .frame(width: Measure.press, height: Measure.press)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help(words.write)
          .accessibilityLabel(words.write)
        }
        NoteCross(name: words.delete, action: onDelete)
      }
      .offset(y: (theme.line(17) - Measure.press) / 2)
      .transition(.opacity)
    default: EmptyView()
    }
  }

  private var hasQuote: Bool {
    switch note.kind {
    case .marked(let quote, _), .writing(let quote): quote != nil
    default: false
    }
  }

  @ViewBuilder private func content(_ words: Words.Remarks) -> some View {
    switch note.kind {
    case .chosen(let canEdit):
      HStack(spacing: 8) {
        MarginButton(words.highlight, kind: .outlineOnGreen, size: .small, action: onHighlight)
        MarginButton(words.note, kind: .outlineOnGreen, size: .small, action: onWrite)
        if canEdit { MarginButton(words.edit, kind: .outlineOnGreen, size: .small, action: onEdit) }
      }
    case .offer(let name):
      HStack(spacing: 8) {
        Text(note.title).font(theme.font(.second)).foregroundStyle(theme.softOnMargin.color).lineLimit(1)
        Spacer(minLength: 4)
        MarginButton(name, kind: .outlineOnGreen, size: .small, action: onWrite)
      }
    case .marked(let quote, let remark):
      VStack(alignment: .leading, spacing: 3) {
        if let quote { quoted(quote) }
        if let remark {
          Text(remark)
            .font(.system(size: Self.remarkSize * theme.textScale))
            .foregroundStyle(theme.text.color)
            .lineLimit(Self.mostLines)
            .fixedSize(horizontal: false, vertical: true)
            .onTapGesture(perform: onWrite)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .onTapGesture(perform: quote == nil ? onWrite : onGo)
      .accessibilityElement(children: .combine)
      .accessibilityAction(named: words.write, onWrite)
      .accessibilityAction(named: words.delete, onDelete)
    case .comment(let text):
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Image(systemName: "text.bubble").font(.system(size: 10.5))
          Text(note.title.isEmpty ? words.comment : note.title).font(theme.font(.second)).lineLimit(1)
        }
        .foregroundStyle(theme.softOnMargin.color)
        .frame(height: theme.line(16))
        Text(text)
          .font(.system(size: Self.remarkSize * theme.textScale))
          .foregroundStyle(theme.text.color)
          .lineLimit(6)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .onTapGesture(perform: onGo)
      .help(text)
      .accessibilityElement(children: .combine)
    case .writing(let quote):
      VStack(alignment: .leading, spacing: 3) {
        if let quote { quoted(quote) }
        RemarkField(text: note.title, hint: words.hint, size: Self.remarkSize, onType: onType, onDone: onDone)
      }
    default: EmptyView()
    }
  }

  private func quoted(_ quote: String) -> some View {
    Text("“" + quote + "”")
      .font(.system(size: Self.quoteSize * theme.textScale, design: .serif).italic())
      .foregroundStyle((isHovered ? theme.text : theme.softOnMargin).color)
      .lineLimit(2)
      .truncationMode(.tail)
      // A hair more than was worked out for it, and the second line would be gone.
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Worked out before it is on the screen, like that of every note.
  @MainActor
  static func height(quote: String?, remark: String?, scale: CGFloat, most: Int = mostLines) -> CGFloat {
    let room = Measure.margin - Measure.noteLeading - trailing(isPlainQuote: quote != nil && remark == nil)
    func high(_ text: String, _ font: NSFont, _ most: CGFloat) -> CGFloat {
      let area = (text as NSString).boundingRect(
        with: CGSize(width: room - 8, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font])
      return min(ceil(area.height), most)
    }
    let plain = NSFont.systemFont(ofSize: remarkSize * scale)
    let serif =
      plain.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: quoteSize * scale) } ?? plain
    let line = ceil(plain.ascender - plain.descender + plain.leading)
    let top = quote.map { high("“" + $0 + "”", serif, ceil(line * 2)) } ?? 0
    let below = remark.map { high($0, plain, line * CGFloat(most)) } ?? 0
    return max(top + below + (top > 0 && below > 0 ? 3 : 0), 18)
  }
}

/// Grows with what is written in it. Return ends it, and Option and Return begin a new line.
private struct RemarkField: View {
  let hint: String
  let size: CGFloat
  let onType: (String) -> Void
  let onDone: () -> Void
  @State private var text: String
  @FocusState private var isFocused: Bool
  @Themed private var theme

  init(text: String, hint: String, size: CGFloat, onType: @escaping (String) -> Void, onDone: @escaping () -> Void) {
    self.hint = hint
    self.size = size
    self.onType = onType
    self.onDone = onDone
    _text = State(initialValue: text)
  }

  var body: some View {
    TextField("", text: $text, prompt: Text(hint).foregroundStyle(theme.softOnMargin.color), axis: .vertical)
      .textFieldStyle(.plain)
      .font(.system(size: size * theme.textScale))
      .foregroundStyle(theme.text.color)
      .tint(Palette.cream.color)
      .focused($isFocused)
      .onAppear {
        isFocused = true
        // The margin is a view of its own, and focus only comes there once the field is in the window.
        DispatchQueue.main.async { isFocused = true }
      }
      .background { TakesKeyboard() }
      .onChange(of: text) { onType(text) }
      .onSubmit(onDone)
      .onExitCommand(perform: onDone)
      .onChange(of: isFocused) { before, now in if before, !now { onDone() } }
      .padding(.horizontal, 6)
      .padding(.vertical, 4)
      .background(Palette.shade.opacity(0.22).color, in: .rounded(Corner.small))
      .padding(.horizontal, -6)
      .accessibilityLabel(hint)
  }
}

/// Gives the keyboard to the field it lies behind. A press in the margin leaves the keyboard where it is, and SwiftUI
/// goes by that, also when it is the field that asks.
private struct TakesKeyboard: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { Finder() }
  func updateNSView(_ view: NSView, context: Context) {}

  private final class Finder: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      DispatchQueue.main.async { [weak self] in
        guard let self, let window else { return }
        // The field is beside this view, under the same parents.
        var parent = superview
        while let here = parent {
          if let field = Self.field(in: here, at: convert(bounds, to: nil)) {
            if window.firstResponder !== field.currentEditor() { window.makeFirstResponder(field) }
            field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
            return
          }
          parent = here.superview
        }
      }
    }

    private static func field(in view: NSView, at place: CGRect) -> NSTextField? {
      if let field = view as? NSTextField, field.isEditable, field.convert(field.bounds, to: nil).intersects(place) {
        return field
      }
      for part in view.subviews { if let field = field(in: part, at: place) { return field } }
      return nil
    }
  }
}
