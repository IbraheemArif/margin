import AppKit
import SwiftUI

// The rows of the last look: what the copy is called, what was read back from it, and what goes on under the buttons.

/// What the copy is called, and a press on it changes that. If the document is called something that is blacked out in it,
/// a sentence over it says so, and the keyboard is there at once.
struct NameLine: View {
  let name: LookName
  let onName: (String) -> Void
  /// Whether the keyboard is in the name.
  let onKeyboard: (Bool) -> Void
  let onEscape: () -> Void
  @Themed private var theme
  @Environment(\.rowsRoom) private var room
  @State private var isChanging = false
  @State private var isHovered = false
  /// The field is in view, and can have the keyboard.
  @State private var isInView = false
  @FocusState private var isFocused: Bool

  nonisolated static let ending = ".pdf"
  private static let fieldHeight: CGFloat = 28

  var body: some View {
    let words = Words.current.look
    let isClean = name.stillSays.isEmpty
    VStack(alignment: .leading, spacing: 6) {
      if let sentence {
        Text(sentence)
          .font(theme.font(isClean ? .body : .flaggedValue))
          .foregroundStyle((isClean ? theme.margin.soft : theme.margin.rust).color)
          .lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
          .contentTransition(.opacity)
          .padding(.top, 5)
      }
      HStack(spacing: 12) {
        Text(words.name)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.soft.color)
          .fixedSize()
          .accessibilityHidden(true)
        // Only what is being changed is a field. Otherwise the keyboard would go there by itself, and Return is for the
        // large button. Nor does the keyboard go anywhere that nobody sees, in a low window with larger text.
        if isChanging || !name.says.isEmpty && hasRoom { field } else { rest }
      }
    }
    .padding(.vertical, 5)
    .frame(maxWidth: .infinity, minHeight: theme.line(38), alignment: .leading)
    .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .animation(theme.animation(.hover), value: isClean)
    .accessibilityElement(children: .contain)
    .onChange(of: isFocused) { _, isFocused in
      if !isFocused {
        isChanging = false
        // It stands there once, and not a second time beside the one that every name gets.
        let name = LookName.withoutEnding(self.name.text)
        if name != self.name.text { onName(name) }
      }
      onKeyboard(isFocused)
    }
    .onDisappear { onKeyboard(false) }
    .onChange(of: name.stillSays) { _, says in
      if !says.isEmpty { AccessibilityNotification.Announcement(words.nameStillSays(says)).post() }
    }
  }

  private var sentence: String? {
    let words = Words.current.look
    if !name.stillSays.isEmpty { return words.nameStillSays(name.stillSays) }
    return name.says.isEmpty ? nil : words.nameSays(name.says)
  }

  private var field: some View {
    MarginField(
      name: Words.current.look.nameOfCopy, text: Binding(get: { name.text }, set: { onName($0) }), hint: name.proposed,
      ending: Self.ending,
      onSubmit: {
        isFocused = false
        isChanging = false
        onKeyboard(false)
      }, onEscape: onEscape
    )
    .focused($isFocused)
    .background { if isInView { TakesKeyboard() } }
    .id(RowsRoom.name)
    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(rowsOfTheLook)) }, action: comeIntoView)
    .onAppear { onKeyboard(true) }
    .onDisappear { isInView = false }
  }

  /// Whether the field can be seen whole among the rows, if they scroll.
  private var hasRoom: Bool { room.map { $0.clear >= theme.grown(Self.fieldHeight) + RowsRoom.softness } ?? true }

  /// First it can be seen, and then it gets the keyboard. Where there is no room for it somebody has pressed the name all
  /// the same, and types in what they see of it.
  private func comeIntoView(_ place: CGRect) {
    guard !isInView else { return }
    if let room, hasRoom, place.minY < -0.5 || place.maxY > room.clear + 0.5 {
      room.show(place)
    } else {
      isInView = true
    }
  }

  /// All of it is seen, however long it is, because this is what the other side reads first.
  private var rest: some View {
    let said = name.text.contains { !$0.isWhitespace } ? name.text : name.proposed
    return Button {
      isChanging = true
    } label: {
      HStack(alignment: .lastTextBaseline, spacing: 2) {
        Text(said)
          .foregroundStyle(theme.margin.text.color)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        // Where it stays while the name is typed.
        Text(Self.ending).foregroundStyle(theme.margin.soft.color)
      }
      .font(theme.font(.body))
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(minHeight: theme.grown(Self.fieldHeight))
      .background {
        MarginFieldGround(isFocused: false)
        if isHovered { RoundedRectangle.rounded(Corner.small).fill(theme.margin.hovered.color) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .help(Words.current.look.changeName)
    .accessibilityLabel(Words.current.look.nameOfCopy)
    .accessibilityValue(said)
    .accessibilityHint(Words.current.look.changeName)
  }
}

/// Gives the keyboard to the field that it lies behind, with all of its words selected. A press in one of our panels leaves
/// the keyboard where it is, and SwiftUI goes by that, also when it is the field that was pressed for.
private struct TakesKeyboard: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { Helper() }
  func updateNSView(_ view: NSView, context: Context) {}

  private final class Helper: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      // The field comes into the window at the same time.
      DispatchQueue.main.async { [weak self] in
        guard let self, window != nil else { return }
        var parent = superview
        while let here = parent {
          if let field = field(in: here) { return field.selectText(nil) }
          parent = here.superview
        }
      }
    }

    private func field(in view: NSView) -> NSTextField? {
      let place = convert(bounds, to: nil)
      if let field = view as? NSTextField, field.isEditable, field.convert(field.bounds, to: nil).intersects(place) {
        return field
      }
      return view.subviews.lazy.compactMap { self.field(in: $0) }.first
    }
  }
}

/// One row. If something about it needs a look, a press on it leads there.
struct LookLine: View {
  let row: LookRow
  let onStep: (LookStep) -> Void
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    if let step = row.step {
      Button {
        onStep(step)
      } label: {
        line.contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .background {
        RoundedRectangle.rounded(Corner.small).fill(theme.margin.hovered.color)
          .padding(.horizontal, -8)
          .opacity(isHovered ? 1 : 0)
      }
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(row.spoken)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { onStep(step) }
    } else {
      line
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
        .accessibilityAddTraits(.isStaticText)
    }
  }

  private var line: some View {
    HStack(spacing: 6) {
      VStack(alignment: .trailing, spacing: 3) {
        if row.value.isEmpty { sentence } else { pair }
        if let second = row.second {
          Text(second)
            .font(theme.font(.second))
            .foregroundStyle(theme.margin.soft.color)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if row.step != nil {
        Chevron(way: .trailing).foregroundStyle(theme.margin.rust.color).accessibilityHidden(true)
      }
    }
    .padding(.vertical, 10)
    .frame(minHeight: theme.line(38))
    .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
  }

  private var sentence: some View {
    Text(row.label)
      .font(theme.font(row.needsLook ? .flaggedValue : .body))
      .foregroundStyle((row.needsLook ? theme.margin.rust : theme.margin.soft).color)
      .lineSpacing(2)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var pair: some View {
    HStack(alignment: .firstTextBaseline, spacing: 18) {
      Text(row.label)
        .font(theme.font(.body))
        .foregroundStyle(theme.margin.soft.color)
        .layoutPriority(1)
      Spacer(minLength: 0)
      Text(row.value)
        .font(theme.font(row.needsLook ? .flaggedValue : .value).monospacedDigit())
        .foregroundStyle((row.needsLook ? theme.margin.rust : theme.margin.text).color)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// A row whose value isn't known before the copy was read back. Its name stands where it stays.
struct PendingLine: View {
  let name: String
  @Themed private var theme

  var body: some View {
    Text(name)
      .font(theme.font(.body))
      .foregroundStyle(theme.margin.soft.color)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: theme.line(38))
      .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
      .padding(.bottom, 1)
      .accessibilityHidden(true)
  }
}

/// A small arrow as wide as a letter, for what leads somewhere.
private struct Chevron: View {
  let way: Edge

  var body: some View {
    Path { path in
      path.move(to: CGPoint(x: 1, y: 1))
      path.addLine(to: CGPoint(x: 5, y: 5))
      path.addLine(to: CGPoint(x: 1, y: 9))
    }
    .stroke(.foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    .frame(width: 6, height: 10)
    .rotationEffect(way == .bottom ? .degrees(90) : .zero)
  }
}

/// Where the rows of the last look are measured in.
private let rowsOfTheLook = "rows of the last look"

/// How much of the rows can be seen where they scroll, for the one that takes the keyboard. Nil where all of them can.
struct RowsRoom {
  static let name = "name of the copy"
  /// How far they fade at both ends.
  static let softness: CGFloat = 18

  /// From the top down to where they begin to fade, over the line that says that there are more.
  var clear: CGFloat
  /// Scrolls until the name, which is at this place now, ends there.
  var show: (CGRect) -> Void
}

private struct RowsRoomKey: EnvironmentKey { static var defaultValue: RowsRoom? { nil } }

extension EnvironmentValues {
  var rowsRoom: RowsRoom? {
    get { self[RowsRoomKey.self] }
    set { self[RowsRoomKey.self] = newValue }
  }
}

private struct Ends: Equatable {
  var first: CGFloat
  var last: CGFloat
}

/// The rows where they don't fit. They end softly, and a line under them says that there are more.
struct LookScroller<Rows: View>: View {
  @ViewBuilder let rows: Rows
  @Themed private var theme
  /// Where they begin and end, from the top of what is seen.
  @State private var ends = Ends(first: 0, last: 0)
  @State private var room: CGFloat = 0

  private static var softness: CGFloat { RowsRoom.softness }
  private var line: CGFloat { theme.line(28) }
  private var clear: CGFloat { room - line - Self.softness }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical) {
        VStack(spacing: 0) {
          rows.environment(\.rowsRoom, RowsRoom(clear: clear) { show($0, with: proxy) })
          Color.clear.frame(height: 1).id(rowsOfTheLook)
        }
        .onGeometryChange(for: Ends.self) { place in
          let frame = place.frame(in: .named(rowsOfTheLook))
          return Ends(first: frame.minY, last: frame.maxY)
        } action: {
          ends = $0
        }
      }
      // It would take its width from the rows, which end where the buttons do. The line under them says that there are more.
      .scrollIndicators(.never)
      .coordinateSpace(.named(rowsOfTheLook))
      .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { room = $0 }
      .mask {
        VStack(spacing: 0) {
          if ends.first < -4 {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.softness)
          }
          Color.black
          if hasMore {
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.softness)
            Color.clear.frame(height: line)
          }
        }
      }
      .overlay(alignment: .bottomLeading) {
        if hasMore {
          Button {
            withAnimation(theme.animation(.slip)) { proxy.scrollTo(rowsOfTheLook, anchor: .bottom) }
          } label: {
            HStack(spacing: 7) {
              Text(Words.current.look.more).font(theme.font(.count))
              Chevron(way: .bottom)
            }
            .foregroundStyle(theme.margin.soft.color)
            .frame(height: line)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .padding(.leading, Measure.noteLeading)
        }
      }
      .animation(theme.animation(.hover), value: hasMore)
    }
  }

  private var hasMore: Bool { ends.last - room > 4 }

  /// An anchor is a part of the way that something can go in what is seen.
  private func show(_ name: CGRect, with proxy: ScrollViewProxy) {
    guard room > name.height else { return }
    proxy.scrollTo(RowsRoom.name, anchor: UnitPoint(x: 0, y: (clear - name.height) / (room - name.height)))
  }
}
