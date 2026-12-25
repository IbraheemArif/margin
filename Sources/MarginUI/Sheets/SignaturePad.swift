import SwiftUI

/// What becomes of a name that is written on the pad.
public enum SignatureGoal: Equatable, Sendable {
  /// It goes on the line on this page at once, or on a page where there is no line, or on several lines.
  case line(page: Int)
  case page(Int)
  case lines(Int)
  /// Nobody has said yet where it goes.
  case keep
}

/// Where a name is written with the pointer. It is kept, so that it can be put on any line after that.
public struct SignaturePad: View {
  public static let width: CGFloat = 660

  fileprivate let kept: [KeptSignature]
  fileprivate let isAnother: Bool
  fileprivate let goal: SignatureGoal
  fileprivate let lasts: Bool
  fileprivate let most: Int?
  fileprivate let ink: [InkStroke]
  fileprivate let onInk: ([InkStroke]) -> Void
  fileprivate let onKeep: ([InkStroke]) -> Void
  fileprivate let onUse: (KeptSignature.ID) -> Void
  fileprivate let onDelete: (KeptSignature.ID) -> Void
  fileprivate let onClose: () -> Void

  /// - Parameters:
  ///   - ink: What was written on it before and neither kept nor cleared.
  ///   - kept: Those that can be used instead of a new one.
  ///   - isAnother: One is kept already, also if it isn't among `kept`.
  ///   - lasts: What is kept is there again after the app was quit.
  ///   - most: How many can be kept, if that many are kept already. It says so then, and takes no other one.
  ///   - onInk: Something else is on it now. Whoever shows the pad remembers it for the next time.
  ///   - onKeep: The strokes as drawn, in points of the pad with the origin at its top left.
  ///   - onUse: A signature kept earlier was chosen instead.
  public init(
    ink: [InkStroke] = [], kept: [KeptSignature] = [], isAnother: Bool? = nil, goal: SignatureGoal = .keep,
    lasts: Bool = true, most: Int? = nil,
    onInk: @escaping ([InkStroke]) -> Void = { _ in }, onKeep: @escaping ([InkStroke]) -> Void,
    onUse: @escaping (KeptSignature.ID) -> Void = { _ in }, onDelete: @escaping (KeptSignature.ID) -> Void = { _ in },
    onClose: @escaping () -> Void
  ) {
    self.ink = ink
    self.kept = kept
    self.isAnother = isAnother ?? !kept.isEmpty
    self.goal = goal
    self.lasts = lasts
    self.most = most
    self.onInk = onInk
    self.onKeep = onKeep
    self.onUse = onUse
    self.onDelete = onDelete
    self.onClose = onClose
  }

  public var body: some View { PadContent(pad: self).sheetCard(width: Self.width) }
}

/// The question who signs, and the pad that it turns into. It stays the same sheet all the while.
public struct SignatureSheet: View {
  private let question: WhoSignsQuestion?
  private let pad: SignaturePad
  @Themed private var theme

  /// - Parameter question: Nil once somebody wants to draw, or if there is nothing to ask.
  public init(question: WhoSignsQuestion?, pad: SignaturePad) {
    self.question = question
    self.pad = pad
  }

  public var body: some View {
    ZStack(alignment: .top) {
      if let question {
        WhoSignsContent(question: question).id(question.id).transition(.opacity)
      } else {
        PadContent(pad: pad).transition(.opacity)
      }
    }
    .sheetCard(width: SignaturePad.width)
    .animation(theme.animation(.slip), value: question == nil)
  }
}

/// All of the pad but its paper.
private struct PadContent: View {
  let pad: SignaturePad

  @Themed private var theme
  @State private var strokes: [InkStroke]
  /// Whether a finger on the trackpad writes without pressing. Only if it is asked for.
  @State private var takesFinger = false
  /// Whether the pointer rubs out.
  @State private var erases = false
  /// What was on the pad before each thing that was done to it.
  @State private var before: [[InkStroke]] = []
  /// The kept one that someone wants to delete, until they have answered.
  @State private var deleting: KeptSignature.ID?

  init(pad: SignaturePad) {
    self.pad = pad
    _strokes = State(initialValue: pad.ink)
  }

  private static let lineInset: CGFloat = 60
  private static let side: CGFloat = 32

  var body: some View {
    let words = Words.current.signature
    let title = pad.isAnother ? words.anotherTitle : words.title
    VStack(spacing: 0) {
      // The room beside the title stays free: other ways to make a signature will stand there.
      SheetHeading(title: title, detail: explanation)
        .padding(EdgeInsets(top: 28, leading: Self.side, bottom: 0, trailing: Self.side))
        .animation(theme.animation(.hover), value: explanation)
      if !pad.kept.isEmpty { keptRow }
      // The empty part over the line may begin beside the words, so that all of it fits in the smallest window with the
      // largest text.
      canvas.padding(.top, pad.kept.isEmpty ? 0 : -8 - 16 * (theme.textScale - 1))
      tools
      foot
    }
    .disabled(deleting != nil)
    .overlay { question }
    // Escape answers the question first.
    .closes { if deleting == nil { pad.onClose() } else { deleting = nil } }
    .onChange(of: strokes) { pad.onInk($1) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }

  private var canvas: some View {
    let words = Words.current.signature
    return SignatureCanvas(
      strokes: strokes, lineInset: Self.lineInset, takesFinger: takesFinger, erases: erases && !strokes.isEmpty
    ) { stroke in
      change(to: strokes + [stroke])
    } onErase: { left in
      change(to: left)
    } onFingerDone: {
      takesFinger = false
    }
    .frame(height: 238)
    .background(alignment: .bottom) {
      theme.padLine.color
        .frame(height: 1)
        .padding(.horizontal, Self.lineInset)
        .offset(y: -52)
    }
    .accessibilityElement()
    .accessibilityLabel("\(words.pad), \(strokes.isEmpty ? words.emptyPad : words.drawn(strokes.count))")
    .accessibilityHint(words.explanation)
    .accessibilityAddTraits([.isImage, .allowsDirectInteraction])
  }

  /// What one writes with. What only makes sense with something on the pad comes with the first stroke, and has its place
  /// before.
  private var tools: some View {
    let words = Words.current.signature
    let hasBegun = !strokes.isEmpty || !before.isEmpty
    return HStack(spacing: 8) {
      Button(words.useFinger) {
        takesFinger.toggle()
        erases = false
      }
      .buttonStyle(LitButtonStyle(isOn: takesFinger))
      .focusEffectDisabled()
      .accessibilityAddTraits(.isToggle)
      .accessibilityValue(takesFinger ? Words.current.general.on : Words.current.general.off)
      Spacer()
      HStack(spacing: 8) {
        PenSwitch(erases: $erases)
          .disabled(strokes.isEmpty)
          .onChange(of: erases) { if $1 { takesFinger = false } }
        MarginButton(words.undo, kind: .outlineOnPaper) { strokes = before.popLast() ?? [] }
          .disabled(before.isEmpty)
        MarginButton(words.clear, kind: .outlineOnPaper) { change(to: []) }
          .disabled(strokes.isEmpty)
      }
      .fixedSize()
      .opacity(hasBegun ? 1 : 0)
      .disabled(!hasBegun)
      .accessibilityHidden(!hasBegun)
      .animation(theme.animation(.hover), value: hasBegun)
    }
    .padding(EdgeInsets(top: 0, leading: Self.side, bottom: 16, trailing: Self.side))
  }

  private var foot: some View {
    let words = Words.current.signature
    return SheetFoot {
      MarginButton(words.cancel, kind: .outlineOnFoot, action: pad.onClose)
      Spacer()
      MarginButton(pad.goal == .keep ? words.keep : words.signWithThis, kind: .deep, key: .main) {
        pad.onKeep(strokes)
      }
      .disabled(!isSignature || pad.most != nil)
    }
  }

  private func change(to new: [InkStroke]) {
    guard new != strokes else { return }
    before.append(strokes)
    strokes = new
    // There is nothing left to rub out.
    if new.isEmpty { erases = false }
  }

  private var question: some View {
    ZStack {
      if let deleting, let kept = pad.kept.first(where: { $0.id == deleting }) {
        Veil { self.deleting = nil }
          .transition(.opacity)
        ForgetSheet(request: .signature(kept.strokes)) {
          self.deleting = nil
          pad.onDelete(deleting)
        } onCancel: {
          self.deleting = nil
        }
        .transition(theme.arrival(y: 8))
      }
    }
    .animation(theme.animation(.slip), value: deleting)
  }

  /// What a press does now, and with a name on the pad what becomes of it.
  private var explanation: String {
    let words = Words.current.signature
    if let most = pad.most { return words.full(most) }
    if takesFinger { return words.fingerExplanation }
    if erases { return words.eraserExplanation }
    guard isSignature else { return words.explanation }
    return switch pad.goal {
    case .line(let page): words.goesOnLine(page, pad.lasts)
    case .page(let page): words.goesOnPage(page, pad.lasts)
    case .lines(let count): words.goesOnLines(count, pad.lasts)
    case .keep: words.isKept(pad.lasts)
    }
  }

  /// A click by mistake leaves a dot, and nobody is called that.
  private var isSignature: Bool {
    let points = strokes.flatMap(\.points)
    guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
      let top = points.map(\.y).min(), let foot = points.map(\.y).max()
    else { return false }
    return max(right - left, foot - top) > 24
  }

  /// Those that are kept come first, over the line for a new one.
  private var keptRow: some View {
    VStack(alignment: .leading, spacing: 10) {
      ScrollView(.horizontal) {
        KeptSignatures(signatures: pad.kept, onUse: pad.onUse) { deleting = $0 }
          .padding(.horizontal, Self.side)
          .padding(.vertical, 6)
      }
      .scrollIndicators(.never)
      Text(Words.current.signature.orNew)
        .font(theme.font(.body))
        .foregroundStyle(theme.paperSoft.color)
        .padding(.horizontal, Self.side)
    }
    .padding(.top, 10)
  }
}

/// The foot of a sheet, a little darker than its paper: *Cancel* at the left and the main button at the far right.
struct SheetFoot<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: 8) { content }
      .padding(EdgeInsets(top: 15, leading: 32, bottom: 15, trailing: 32))
      .background(Palette.paperFoot.color)
  }
}

/// *Pen* and *Eraser*: one switch of two parts that are as wide as each other, and the one in hand is lit.
private struct PenSwitch: View {
  @Binding var erases: Bool
  @Themed private var theme

  private static let gap: CGFloat = 2

  var body: some View {
    let words = Words.current.signature
    let outline = RoundedRectangle.rounded(Corner.large)
    HStack(spacing: 0) {
      part(words.write, isOn: !erases) { erases = false }
      part(words.erase, isOn: erases) { erases = true }
    }
    .padding(Self.gap)
    .frame(height: theme.grown(32))
    .overlay { outline.strokeBorder(theme.paperOutline.color) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.inHand)
  }

  private func part(_ name: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
    Button(name, action: action)
      .buttonStyle(
        LitButtonStyle(
          isOn: isOn, width: 62 * theme.textScale, height: theme.grown(32) - 2 * Self.gap,
          corner: Corner.large - Self.gap, hasOutline: false)
      )
      .focusEffectDisabled()
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// A button on paper that is lit while what it names is so. It never changes its name for that.
private struct LitButtonStyle: ButtonStyle {
  let isOn: Bool
  var width: CGFloat?
  var height: CGFloat?
  var corner = Corner.large
  /// Round it while it isn't lit as well.
  var hasOutline = true

  func makeBody(configuration: Configuration) -> some View {
    LitButtonFace(style: self, label: configuration.label, isPressed: configuration.isPressed)
  }
}

private struct LitButtonFace<Label: View>: View {
  let style: LitButtonStyle
  let label: Label
  let isPressed: Bool

  @Themed private var theme
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.isFocused) private var isFocused
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle.rounded(style.corner)
    label
      .font(theme.font(.button))
      .foregroundStyle((isEnabled ? Palette.ink : Palette.dimmed).color)
      .lineLimit(1)
      .padding(.horizontal, style.width == nil ? 15 : 0)
      .frame(width: style.width, height: style.height ?? theme.grown(32))
      .background {
        shape.fill(ground)
        if style.isOn {
          shape.strokeBorder(Palette.find.opacity(isEnabled ? 1 : 0.5).color)
        } else if style.hasOutline {
          shape.strokeBorder(theme.paperOutline.color)
        }
      }
      .focusRing(isFocused, corner: style.corner, on: .paper)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(theme.animation(.hover), value: style.isOn)
  }

  private var ground: Color {
    if isPressed { return theme.lit(0.2) }
    if style.isOn { return theme.lit(0.14) }
    return isHovered && isEnabled ? theme.wash(Palette.deep, 0.05, on: Palette.paper) : Palette.deep.opacity(0).color
  }
}
