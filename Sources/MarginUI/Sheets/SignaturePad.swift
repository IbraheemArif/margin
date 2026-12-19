import SwiftUI
import os

/// A signature the person has kept.
public struct KeptSignature: Identifiable, Equatable, Sendable {
  public let id: String
  public var strokes: [InkStroke]

  public init(id: String, strokes: [InkStroke]) {
    self.id = id
    self.strokes = strokes
  }
}

/// Draws a name once, so it can be put on any line after that.
public struct SignaturePad: View {
  public static let width: CGFloat = 640

  private let kept: [KeptSignature]
  private let most: Int?
  private let onKeep: ([InkStroke]) -> Void
  private let onUse: (KeptSignature.ID) -> Void
  private let onDelete: (KeptSignature.ID) -> Void
  private let onClose: () -> Void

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

  /// - Parameters:
  ///   - most: How many can be kept, if that many are kept already. It says so then, and takes no other one.
  ///   - onKeep: The strokes as drawn, in points of the pad with the origin at its top left.
  ///   - onUse: A signature kept earlier was chosen instead.
  public init(
    kept: [KeptSignature] = [], most: Int? = nil, onKeep: @escaping ([InkStroke]) -> Void,
    onUse: @escaping (KeptSignature.ID) -> Void = { _ in }, onDelete: @escaping (KeptSignature.ID) -> Void = { _ in },
    onClose: @escaping () -> Void
  ) {
    self.init(strokes: [], kept: kept, most: most, onKeep: onKeep, onUse: onUse, onDelete: onDelete, onClose: onClose)
  }

  /// Starts with ink on it, for the gallery.
  package init(
    strokes: [InkStroke], kept: [KeptSignature] = [], most: Int? = nil, onKeep: @escaping ([InkStroke]) -> Void,
    onUse: @escaping (KeptSignature.ID) -> Void = { _ in }, onDelete: @escaping (KeptSignature.ID) -> Void = { _ in },
    onClose: @escaping () -> Void
  ) {
    self.kept = kept
    self.most = most
    self.onKeep = onKeep
    self.onUse = onUse
    self.onDelete = onDelete
    self.onClose = onClose
    _strokes = State(initialValue: strokes)
  }

  public var body: some View {
    let words = Words.current.signature
    VStack(spacing: 0) {
      SheetHeading(title: words.title, detail: explanation)
        .padding(EdgeInsets(top: 28, leading: 32, bottom: 0, trailing: 32))
        .animation(theme.animation(.hover), value: explanation)

      SignatureCanvas(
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
        theme.signatureLine.color
          .frame(height: 1)
          .padding(.horizontal, Self.lineInset)
          .offset(y: -52)
      }
      .accessibilityElement()
      .accessibilityLabel("\(words.pad), \(strokes.isEmpty ? words.emptyPad : words.drawn(strokes.count))")
      .accessibilityHint(words.explanation)
      .accessibilityAddTraits([.isImage, .allowsDirectInteraction])

      if !kept.isEmpty { keptRow }

      HStack(spacing: 8) {
        MarginButton(words.cancel, kind: .outlineOnPaper, action: onClose)
        MarginButton(takesFinger ? words.useMouse : words.useFinger, kind: .outlineOnPaper) {
          takesFinger.toggle()
          erases = false
        }
        Spacer()
        MarginButton(erases ? words.write : words.erase, kind: .outlineOnPaper) {
          erases.toggle()
          takesFinger = false
        }
        .disabled(strokes.isEmpty)
        MarginButton(words.undo, kind: .outlineOnPaper) { strokes = before.popLast() ?? [] }
          .disabled(before.isEmpty)
        MarginButton(words.clear, kind: .outlineOnPaper) { change(to: []) }
          .disabled(strokes.isEmpty)
        MarginButton(words.keep, kind: .deep, key: .main) { onKeep(strokes) }
          .disabled(!isSignature || most != nil)
      }
      .padding(EdgeInsets(top: 15, leading: 18, bottom: 15, trailing: 18))
      .background(Palette.paperFoot.color)
    }
    .disabled(deleting != nil)
    .overlay { question }
    .sheetCard(width: Self.width)
    // Escape answers the question first.
    .closes { if deleting == nil { onClose() } else { deleting = nil } }
    .preference(key: HoldsWork.self, value: !strokes.isEmpty)
    .accessibilityLabel(words.title)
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
      if let deleting {
        Veil { self.deleting = nil }
          .transition(.opacity)
        ForgetSheet(request: .signature) {
          self.deleting = nil
          onDelete(deleting)
        } onCancel: {
          self.deleting = nil
        }
        .transition(theme.arrival(y: 8))
      }
    }
    .animation(theme.animation(.slip), value: deleting)
  }

  private static let lineInset: CGFloat = 60

  private var explanation: String {
    let words = Words.current.signature
    if let most { return words.full(most) }
    if takesFinger { return words.fingerExplanation }
    if erases { return words.eraserExplanation }
    return isSignature ? words.finished : words.explanation
  }

  /// A click by mistake leaves a dot, and nobody is called that.
  private var isSignature: Bool {
    let points = strokes.flatMap(\.points)
    guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
      let top = points.map(\.y).min(), let foot = points.map(\.y).max()
    else { return false }
    return max(right - left, foot - top) > 24
  }

  private var keptRow: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(Words.current.signature.kept)
        .font(theme.font(.second))
        .foregroundStyle(theme.paperSoft.color)
        .padding(.horizontal, 32)
      ScrollView(.horizontal) {
        KeptSignatures(signatures: kept, onUse: onUse) { deleting = $0 }
          .padding(.horizontal, 32)
          .padding(.vertical, 6)
      }
      .scrollIndicators(.never)
    }
    .padding(.top, 2)
    .padding(.bottom, 12)
  }
}

/// The signatures kept on this Mac, side by side. Each can be used or deleted.
public struct KeptSignatures: View {
  private let signatures: [KeptSignature]
  private let onUse: ((KeptSignature.ID) -> Void)?
  private let onDelete: (KeptSignature.ID) -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - onUse: Nil where there is nothing to sign, as in the settings.
  ///   - onDelete: Ask before it is gone.
  public init(
    signatures: [KeptSignature], onUse: ((KeptSignature.ID) -> Void)?,
    onDelete: @escaping (KeptSignature.ID) -> Void
  ) {
    self.signatures = signatures
    self.onUse = onUse
    self.onDelete = onDelete
  }

  public var body: some View {
    HStack(spacing: 10) {
      ForEach(Array(signatures.enumerated()), id: \.element.id) { index, signature in
        SignatureCard(
          signature: signature, name: Words.current.signature.keptName(index + 1),
          onUse: onUse.map { use in { use(signature.id) } }, onDelete: { onDelete(signature.id) }
        )
        .transition(theme.arrival())
      }
    }
    .animation(theme.animation(.note), value: signatures.map(\.id))
  }
}

private struct SignatureCard: View {
  let signature: KeptSignature
  let name: String
  let onUse: (() -> Void)?
  let onDelete: () -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false
  @FocusState private var isFocused: Bool
  @FocusState private var deleteHasFocus: Bool

  var body: some View {
    let words = Words.current.signature
    let shape = RoundedRectangle(cornerRadius: Corner.large, style: .circular)
    let showsDelete = isHovered || deleteHasFocus || isFocused || pose.contains(.hovered)
    Button {
      onUse?()
    } label: {
      SignatureShape(strokes: signature.strokes)
        .fill(Palette.pen.color)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(width: 138, height: 62)
        .background(isHovered && onUse != nil ? Palette.paperFoot.color : Palette.paper.color, in: shape)
        .overlay { shape.strokeBorder(theme.paperOutline.color) }
        .contentShape(shape)
    }
    .buttonStyle(.plain)
    .focused($isFocused)
    .focusEffectDisabled()
    .focusRing(isFocused, corner: Corner.large, on: .paper)
    .onDeleteCommand(perform: onDelete)
    .accessibilityLabel(name)
    .accessibilityAction(named: words.delete, onDelete)
    .overlay(alignment: .topTrailing) {
      Button(action: onDelete) {
        Icon(.close, size: 12, weight: 1.2)
          .foregroundStyle(Palette.cream.color)
          .frame(width: 20, height: 20)
          .background(Palette.deep.color, in: Circle())
          .padding(Self.reach)
          .contentShape(CrossArea(reach: Self.reach))
      }
      .buttonStyle(.plain)
      .padding(-Self.reach)
      .focused($deleteHasFocus)
      .focusEffectDisabled()
      .focusRing(deleteHasFocus, corner: 10, on: .paper)
      .help(words.delete)
      .accessibilityLabel("\(words.delete), \(name)")
      .offset(x: Self.reach, y: -Self.reach)
      .opacity(showsDelete ? 1 : 0)
      .allowsHitTesting(showsDelete)
    }
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: showsDelete)
    .contextMenu { Button(words.delete, action: onDelete) }
  }

  /// How far the cross looks out over the corner of the card, and how far beside it a press still means it.
  private static let reach: CGFloat = 6
}

/// Where the cross of a card takes a press: on itself, and a little beside it. But not on the card, where a press means
/// the signature.
private struct CrossArea: Shape {
  let reach: CGFloat

  func path(in rect: CGRect) -> Path {
    let cross = rect.insetBy(dx: reach, dy: reach)
    let card = CGRect(x: cross.maxX - reach - 200, y: cross.minY + reach, width: 200, height: 200)
    return Path(ellipseIn: rect).subtracting(Path(card)).union(Path(ellipseIn: cross))
  }
}

/// Strokes as a shape, as large as fits.
public struct SignatureShape: Shape {
  private let strokes: [InkStroke]

  public init(strokes: [InkStroke]) {
    self.strokes = strokes
  }

  public func path(in rect: CGRect) -> Path {
    let outline = Outlines.outline(of: strokes)
    let bounds = outline.boundingBoxOfPath
    guard !outline.isEmpty, bounds.width > 0, bounds.height > 0 else { return Path() }
    let scale = min(rect.width / bounds.width, rect.height / bounds.height)
    let fit = CGAffineTransform(translationX: rect.midX, y: rect.midY)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -bounds.midX, y: -bounds.midY)
    return Path(outline).applying(fit)
  }
}

/// The outlines worked out lately. A shape is asked for its path whenever the view round it changes.
private enum Outlines {
  private struct Entry: @unchecked Sendable {
    let strokes: [InkStroke]
    /// Nothing changes a path after it is made, so it can be shared.
    let path: CGPath
  }

  private static let limit = 24
  private static let entries = OSAllocatedUnfairLock(initialState: [Entry]())

  static func outline(of strokes: [InkStroke]) -> CGPath {
    if let known = entries.withLock({ $0.first { $0.strokes == strokes } }) { return known.path }
    let entry = Entry(strokes: strokes, path: Ink.outline(strokes))
    entries.withLock { $0 = [entry] + $0.prefix(limit - 1) }
    return entry.path
  }
}
