import AppKit
import SwiftUI

/// Words that a note is about, on the highlighter they were marked with.
public struct MarginQuote: Equatable, Sendable, ExpressibleByStringLiteral {
  public var text: String
  /// Nil if they aren't highlighted.
  public var ink: Swatch?

  public init(_ text: String, ink: Swatch? = .yellow) { (self.text, self.ink) = (text, ink) }
  public init(stringLiteral text: String) { self.init(text) }
}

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
  @Environment(\.marginWidth) private var marginWidth
  @Environment(\.controlPose) private var pose
  @State private var isPointedAt = false

  nonisolated static func == (a: RemarkRow, b: RemarkRow) -> Bool {
    MainActor.assumeIsolated { a.note.looks(like: b.note) && a.isActive == b.isActive && a.height == b.height }
  }

  private static let quoteSize: CGFloat = 12
  private static let commentSize: CGFloat = 13.5
  private static let mostLines = 14
  private static let mostOfComment = 6

  var body: some View {
    let words = Words.current.remarks
    content(words)
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Self.trailing(isPlainQuote: isPlainQuote))
      .frame(width: marginWidth, height: height, alignment: .topLeading)
      .background {
        if hasLine {
          MarginLine(isHovered: isHovered, isActive: isActive).padding(.vertical, -Measure.noteSpacing / 2)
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

  /// The room for the bin is always kept, and before it that for the pencil, so that nothing lies on the words or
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
              .foregroundStyle(theme.margin.soft.color)
              .frame(width: Measure.press, height: Measure.press)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .onlyForTab()
          .help(words.write)
          .accessibilityLabel(words.write)
        }
        // A cross would only close it, and this deletes what somebody wrote.
        Button(action: onDelete) {
          Icon(.delete, size: 14)
            .foregroundStyle(theme.margin.soft.color)
            .frame(width: Measure.press, height: Measure.press)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onlyForTab()
        .help(words.delete)
        .accessibilityLabel(words.delete)
        .padding(.trailing, Measure.noteCross - Measure.press / 2)
      }
      .offset(y: (theme.line(17) - Measure.press) / 2)
      .transition(.opacity)
    default: EmptyView()
    }
  }

  /// What can be done isn't a note of its own.
  private var hasLine: Bool {
    switch note.kind {
    case .chosen, .offer: false
    default: true
    }
  }

  @ViewBuilder private func content(_ words: Words.Remarks) -> some View {
    switch note.kind {
    case .chosen(let canEdit):
      if canEdit {
        ViewThatFits(in: .horizontal) {
          chosen(words, edit: words.edit)
          chosen(words, edit: words.editInShort)
        }
      } else {
        chosen(words, edit: nil)
      }
    case .offer(let name):
      HStack(spacing: 8) {
        // Only a page that is crooked has such a note.
        ViewThatFits(in: .horizontal) {
          Text(note.title)
          Text(Words.current.pages.isCrookedInShort)
        }
        .font(theme.font(.second)).foregroundStyle(theme.margin.soft.color).lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.title)
        .accessibilityAddTraits(.isStaticText)
        .frame(maxWidth: .infinity, alignment: .leading)
        MarginButton(name, kind: .outlineOnMargin, size: .small, action: onWrite).onlyForTab().fixedSize()
      }
    case .marked(let quote, let remark):
      VStack(alignment: .leading, spacing: 3) {
        if let quote { quoted(quote) }
        if let remark {
          Text(remark)
            .font(HandFont.font(size: HandFont.size * theme.textScale))
            .foregroundStyle(theme.margin.pen.color)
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
        .foregroundStyle(theme.margin.soft.color)
        .frame(height: theme.line(16))
        Text(text)
          .font(.system(size: Self.commentSize * theme.textScale))
          .foregroundStyle(theme.margin.text.color)
          .lineLimit(Self.mostOfComment)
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
        // Its box goes round the words, which stand where they will stand when the note is finished.
        RemarkField(text: note.title, hint: words.hint, onType: onType, onDone: onDone)
          .padding(.vertical, -RemarkField.inset)
        HStack(spacing: 14) {
          Button(words.done, action: onDone).buttonStyle(MarginLinkStyle(padding: 7)).onlyForTab()
          Button(words.delete, action: onDelete).buttonStyle(MarginLinkStyle(padding: 7)).onlyForTab()
        }
        .padding(.leading, -7)
        .frame(height: theme.line(Self.buttonsHeight))
        .padding(.top, RemarkField.inset + 2)
      }
    default: EmptyView()
    }
  }

  /// What can be done with words that are selected.
  private func chosen(_ words: Words.Remarks, edit: String?) -> some View {
    HStack(spacing: 8) {
      MarginButton(words.highlight, kind: .outlineOnMargin, size: .small, action: onHighlight).onlyForTab()
      MarginButton(words.note, kind: .outlineOnMargin, size: .small, action: onWrite).onlyForTab()
      if let edit {
        MarginButton(edit, kind: .outlineOnMargin, size: .small, action: onEdit).onlyForTab()
          .accessibilityLabel(words.edit)
      }
    }
  }

  private func quoted(_ quote: MarginQuote) -> some View {
    let room = (marginWidth ?? Measure.margin) - Measure.noteLeading - Self.trailing(isPlainQuote: isPlainQuote)
    let shown = Self.fitted(quote.text, scale: theme.textScale, room: room)
    var words = AttributedString(shown.words)
    // As strong as on the page.
    words.backgroundColor = quote.ink?.tint.opacity(0.4).color
    return Text(AttributedString("“") + words + AttributedString(shown.isWhole ? "”" : "…”"))
      .font(.system(size: Self.quoteSize * theme.textScale))
      .foregroundStyle((isHovered || quote.ink != nil ? theme.margin.text : theme.margin.soft).color)
      .lineLimit(2)
      .truncationMode(.tail)
      // A hair more than was worked out for it, and the second line would be gone.
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// As many whole words of a quote as two lines have room for.
  @MainActor
  static func fitted(_ quote: String, scale: CGFloat, room: CGFloat) -> (words: String, isWhole: Bool) {
    let font = NSFont.systemFont(ofSize: quoteSize * scale)
    let most = ceil(font.ascender - font.descender + font.leading) * 2 + 1
    func fits(_ text: String) -> Bool {
      let area = (text as NSString).boundingRect(
        with: CGSize(width: room - 8, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font])
      return ceil(area.height) <= most
    }
    // Nothing longer than this fits in two lines of any margin.
    let start = String(quote.prefix(400))
    if start == quote, fits("“" + quote + "”") { return (quote, true) }
    let words = start.split(whereSeparator: \.isWhitespace)
    var (some, tooMany) = (0, words.count + 1)
    while tooMany - some > 1 {
      let middle = (some + tooMany) / 2
      if fits("“" + words.prefix(middle).joined(separator: " ") + "…”") { some = middle } else { tooMany = middle }
    }
    // One endless word is cut where the line ends.
    return some == 0 ? (start, true) : (words.prefix(some).joined(separator: " "), false)
  }

  /// Under a note that is being written: what ends it and what deletes it, with the room over them.
  static func underWriting(scale: CGFloat) -> CGFloat { (buttonsHeight * scale).rounded() + RemarkField.inset + 5 }
  private static let buttonsHeight: CGFloat = 28

  /// Worked out before it is on the screen, like that of every note.
  @MainActor
  static func height(
    quote: MarginQuote?, remark: String? = nil, comment: String? = nil, scale: CGFloat, width: CGFloat
  ) -> CGFloat {
    let room = width - Measure.noteLeading - trailing(isPlainQuote: quote != nil && remark == nil)
    func high(_ text: String, _ font: NSFont, _ most: CGFloat) -> CGFloat {
      let area = (text as NSString).boundingRect(
        with: CGSize(width: room - 8, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font])
      return min(ceil(area.height), most)
    }
    func line(_ font: NSFont) -> CGFloat { ceil(font.ascender - font.descender + font.leading) }
    let (small, plain) = (NSFont.systemFont(ofSize: quoteSize * scale), NSFont.systemFont(ofSize: commentSize * scale))
    let hand = HandFont.nsFont(size: HandFont.size * scale)
    let top = quote.map { high("“" + $0.text + "”", small, line(small) * 2) } ?? 0
    let below =
      remark.map { high($0, hand, line(hand) * CGFloat(mostLines)) }
      ?? comment.map { high($0, plain, line(plain) * CGFloat(mostOfComment)) } ?? 0
    return max(top + below + (top > 0 && below > 0 ? 3 : 0), 18)
  }
}

/// Grows with what is written in it. Return ends it, and Option and Return begin a new line.
private struct RemarkField: View {
  /// Between the words and the box round them.
  static let inset: CGFloat = 4
  let hint: String
  let onType: (String) -> Void
  let onDone: () -> Void
  @State private var text: String
  @FocusState private var isFocused: Bool
  @Themed private var theme

  init(text: String, hint: String, onType: @escaping (String) -> Void, onDone: @escaping () -> Void) {
    self.hint = hint
    self.onType = onType
    self.onDone = onDone
    _text = State(initialValue: text)
  }

  var body: some View {
    TextField("", text: $text, axis: .vertical)
      .textFieldStyle(.plain)
      .font(HandFont.font(size: HandFont.size * theme.textScale))
      .foregroundStyle(theme.margin.pen.color)
      .tint(Palette.find.color)
      .background(alignment: .leading) {
        // macOS has a colour of its own for the hint of a field, and it is too pale for this ground.
        if text.isEmpty {
          Text(hint)
            .font(HandFont.font(size: HandFont.size * theme.textScale))
            .foregroundStyle(theme.margin.hint.color)
            .lineLimit(1)
            .accessibilityHidden(true)
        }
      }
      .focused($isFocused)
      .onAppear {
        isFocused = true
        // The margin is a view of its own, and focus only comes there once the field is in the window.
        DispatchQueue.main.async { isFocused = true }
      }
      .background { FieldHelp() }
      .onChange(of: text) { onType(text) }
      .onSubmit(onDone)
      .onExitCommand(perform: onDone)
      .onChange(of: isFocused) { before, now in if before, !now { onDone() } }
      .padding(.horizontal, 6)
      .padding(.vertical, Self.inset)
      .background {
        let shape = RoundedRectangle.rounded(Corner.small)
        shape.fill(theme.wash(theme.margin.hovered, on: Palette.margin))
        shape.strokeBorder(theme.margin.outline.color)
      }
      .padding(.horizontal, -6)
      .accessibilityLabel(hint)
  }
}

/// Does two things for the field it lies behind that SwiftUI doesn't. It gives it the keyboard: a press in the margin
/// leaves the keyboard where it is, and SwiftUI goes by that, also when it is the field that asks. And it lets the lines
/// become as long as the field when the margin gets another width while somebody writes.
private struct FieldHelp: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { Helper() }
  func updateNSView(_ view: NSView, context: Context) {}

  private final class Helper: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      DispatchQueue.main.async { [weak self] in
        guard let self, let window, let field else { return }
        if window.firstResponder !== field.currentEditor() { window.makeFirstResponder(field) }
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
      }
    }

    override func setFrameSize(_ size: NSSize) {
      let isOther = size.width != frame.width
      super.setFrameSize(size)
      guard isOther, window != nil else { return }
      // The letters are in a text view that is lent to the field, and it keeps the length its lines began with.
      DispatchQueue.main.async { [weak self] in
        guard let editor = self?.field?.currentEditor() as? NSTextView, let container = editor.textContainer else {
          return
        }
        container.size.width = editor.frame.width
      }
    }

    /// It is beside this view, under the same parents.
    private var field: NSTextField? {
      var parent = superview
      while let here = parent {
        if let field = Self.field(in: here, at: convert(bounds, to: nil)) { return field }
        parent = here.superview
      }
      return nil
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
