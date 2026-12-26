import SwiftUI

/// A kept signature, and where it stands in the document.
public struct SignatureChoice: Identifiable, Equatable, Sendable {
  public var signature: KeptSignature
  /// Empty if it stands nowhere.
  public var places: [Words.SignedPlace]
  public var id: String { signature.id }

  public init(signature: KeptSignature, places: [Words.SignedPlace] = []) {
    self.signature = signature
    self.places = places
  }
}

/// Asks who signs a line, where something speaks against the signature in use.
///
/// Nothing is chosen at first, and Return does nothing then: nobody signs with somebody else's name by pressing on.
public struct WhoSignsQuestion {
  let id: UUID
  let reason: String
  let choices: [SignatureChoice]
  let isSomebodyNew: Bool
  let onChoose: (SignatureChoice.ID) -> Void
  let onDraw: () -> Void
  let onClose: () -> Void

  /// - Parameters:
  ///   - id: Another one each time it is asked, so that nothing is lit from the last time.
  ///   - reason: Why it is asked.
  ///   - choices: The one that was used last first.
  ///   - isSomebodyNew: Each of them stands at the name of somebody else, so the right one can only be drawn.
  ///   - onDraw: The sheet turns into the pad.
  public init(
    id: UUID = UUID(), reason: String, choices: [SignatureChoice], isSomebodyNew: Bool,
    onChoose: @escaping (SignatureChoice.ID) -> Void,
    onDraw: @escaping () -> Void, onClose: @escaping () -> Void
  ) {
    self.id = id
    self.reason = reason
    self.choices = choices
    self.isSomebodyNew = isSomebodyNew
    self.onChoose = onChoose
    self.onDraw = onDraw
    self.onClose = onClose
  }
}

/// All of the question but its paper.
struct WhoSignsContent: View {
  let question: WhoSignsQuestion

  @Themed private var theme
  @FocusState private var hasKeys: Bool
  @State private var lit: SignatureChoice.ID?
  /// Where the pointer rested when it last meant nothing: when the sheet came, and after a key.
  @State private var rest: CGPoint?
  @State private var pointer: CGPoint?
  /// The second half of the double click that opened the sheet.
  @State private var press = DoublePress()
  /// How much of the list is out of view under its foot.
  @State private var below: CGFloat = 0

  private static let space = "WhoSigns"
  /// As many as are seen at once.
  private static let most = 4

  init(question: WhoSignsQuestion) { self.question = question }

  private var rowHeight: CGFloat { theme.grown(72) }
  private var scrolls: Bool { question.choices.count > Self.most }

  var body: some View {
    let words = Words.current.signature
    VStack(spacing: 0) {
      SheetHeading(title: words.whoSigns, detail: question.reason)
        .padding(EdgeInsets(top: 28, leading: 32, bottom: 18, trailing: 32))
      list
      SheetFoot {
        MarginButton(words.cancel, kind: .outlineOnFoot, action: question.onClose)
        Spacer()
        MarginButton(
          words.drawAnother, kind: question.isSomebodyNew ? .deep : .outlineOnFoot, action: question.onDraw)
      }
      .padding(.top, scrolls ? 0 : 20)
    }
    .coordinateSpace(.named(Self.space))
    .closes(question.onClose)
    .onAppear {
      hasKeys = true
      AccessibilityNotification.Announcement("\(words.whoSigns) \(question.reason)").post()
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("\(words.whoSigns) \(question.reason)")
  }

  private var list: some View {
    ScrollViewReader { reader in
      VStack(spacing: 0) {
        Group {
          if scrolls {
            // With a mouse there is a bar at the right all the time. It lies beside the words, which stay where they are.
            ScrollView {
              rows.frame(width: SignaturePad.width).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
            .coordinateSpace(.named("rows"))
            .frame(width: SignaturePad.width, height: rowHeight * CGFloat(Self.most))
            .mask { fade }
            more { reader.scrollTo(question.choices.last?.id, anchor: .bottom) }
          } else {
            rows
          }
        }
      }
      .focusable()
      .focused($hasKeys)
      .focusEffectDisabled()
      .onKeyPress(keys: [.upArrow, .downArrow, .home, .end], phases: [.down, .repeat]) { key in
        go(key.key)
        reader.scrollTo(lit)
        return .handled
      }
      .onKeyPress(keys: [.return, .space], phases: [.down, .repeat]) { key in
        // Held down it means nothing, nor does Space, which may have opened this.
        if key.key == .return, key.phase == .down, let lit { question.onChoose(lit) }
        return .handled
      }
    }
  }

  private var rows: some View {
    let (scrolls, seen) = (scrolls, rowHeight * CGFloat(Self.most))
    return VStack(spacing: 0) {
      ForEach(question.choices) { choice in
        ChoiceRow(choice: choice, isLit: choice.id == lit, height: rowHeight) {
          if !press.isSecond() { question.onChoose(choice.id) }
        }
        .id(choice.id)
        .onContinuousHover(coordinateSpace: .named(Self.space)) { phase in
          switch phase {
          case .active(let place): point(place, at: choice.id)
          case .ended: if lit == choice.id, pointer != rest { lit = nil }
          }
        }
      }
    }
    .overlay(alignment: .top) { theme.paperLine.color.frame(height: 1).padding(.horizontal, 32) }
    .onGeometryChange(for: CGFloat.self) { proxy in
      scrolls ? proxy.frame(in: .named("rows")).maxY - seen : 0
    } action: {
      below = $0
    }
  }

  /// The pointer lights a row, but only once it was moved. The sheet may have opened under it, and whoever presses Return
  /// then means none.
  private func point(_ place: CGPoint, at id: SignatureChoice.ID) {
    pointer = place
    guard let rest else { return self.rest = place }
    guard hypot(place.x - rest.x, place.y - rest.y) > 1.5 else { return }
    self.rest = CGPoint(x: -1000, y: -1000)
    if lit != id { lit = id }
  }

  private func go(_ key: KeyEquivalent) {
    let ids = question.choices.map(\.id)
    guard !ids.isEmpty else { return }
    let here = lit.flatMap(ids.firstIndex)
    let next =
      switch key {
      case .upArrow: here.map { max($0 - 1, 0) } ?? ids.count - 1
      case .downArrow: here.map { min($0 + 1, ids.count - 1) } ?? 0
      case .home: 0
      default: ids.count - 1
      }
    lit = ids[next]
    // The rows may move under the pointer now.
    rest = pointer
    AccessibilityNotification.Announcement(Words.current.signature.choice(question.choices[next].places)).post()
  }

  private var fade: some View {
    VStack(spacing: 0) {
      Color.black
      LinearGradient(colors: [.black, .black.opacity(below > 1 ? 0 : 1)], startPoint: .top, endPoint: .bottom)
        .frame(height: 18)
    }
  }

  private func more(_ go: @escaping () -> Void) -> some View {
    let words = Words.current.signature
    return Button(action: go) {
      HStack(spacing: 4) {
        Text(words.moreBelow).font(theme.font(.button))
        Icon(.next, size: 14)
      }
      .foregroundStyle(theme.paperSoft.color)
      .frame(maxWidth: .infinity)
      .frame(height: theme.grown(28))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .opacity(below > 1 ? 1 : 0)
    .disabled(below <= 1)
    .accessibilityHidden(true)
  }
}

/// One of them: the ink as it looks on paper, and where it stands in the document.
private struct ChoiceRow: View {
  let choice: SignatureChoice
  let isLit: Bool
  let height: CGFloat
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.signature
    Button(action: action) {
      HStack(spacing: 24) {
        SignatureShape(strokes: choice.signature.strokes, isLeading: true)
          .fill(Palette.pen.color)
          .frame(width: 220, height: 48)
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 2) {
          ForEach(Array(choice.places.prefix(2).enumerated()), id: \.offset) { _, place in
            Text(words.place(place)).lineLimit(1).truncationMode(.middle)
          }
        }
        .font(theme.font(.body))
        .foregroundStyle(theme.paperSoft.color)
      }
      .padding(.horizontal, 32)
      .frame(height: height)
      .contentShape(Rectangle())
    }
    .buttonStyle(ChoiceStyle(isLit: isLit))
    .focusable(false)
    .accessibilityLabel(words.choice(choice.places))
    .accessibilityHint(words.choiceHint)
    .accessibilityAddTraits(isLit ? .isSelected : [])
  }
}

private struct ChoiceStyle: ButtonStyle {
  let isLit: Bool
  @Themed private var theme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(configuration.isPressed ? theme.lit(0.18) : isLit ? theme.lit() : Palette.find.opacity(0).color)
      .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1).padding(.horizontal, 32) }
      .animation(theme.animation(.hover), value: isLit)
  }
}
