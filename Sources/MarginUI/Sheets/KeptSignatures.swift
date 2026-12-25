import SwiftUI

/// A signature the person has kept.
public struct KeptSignature: Identifiable, Equatable, Sendable {
  public let id: String
  public var strokes: [InkStroke]

  public init(id: String, strokes: [InkStroke]) {
    self.id = id
    self.strokes = strokes
  }
}

/// The signatures kept on this Mac, side by side. Each can be used or deleted.
public struct KeptSignatures: View {
  private let signatures: [KeptSignature]
  private let onUse: ((KeptSignature.ID) -> Void)?
  private let onDelete: (KeptSignature.ID) -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - onUse: Nil where there is nothing to sign, as in the settings. There the word *Delete* stands under each, and on
  ///     the pad each has a bin.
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
    let words = Words.current.signature
    HStack(spacing: 10) {
      ForEach(Array(signatures.enumerated()), id: \.element.id) { index, signature in
        let name = words.keptName(index + 1)
        Group {
          if let onUse {
            UsableSignature(signature: signature, name: name, onUse: { onUse(signature.id) }) {
              onDelete(signature.id)
            }
          } else {
            VStack(alignment: .leading, spacing: 8) {
              SignatureOnCard(strokes: signature.strokes, isLit: false)
                .accessibilityElement()
                .accessibilityLabel(name)
                .accessibilityAddTraits(.isImage)
              MarginButton(words.delete, kind: .forGood, size: .small) { onDelete(signature.id) }
                .accessibilityLabel("\(words.delete), \(name)")
            }
          }
        }
        .transition(theme.arrival())
      }
    }
    .animation(theme.animation(.note), value: signatures.map(\.id))
  }
}

/// The card, with a name as it looks on paper.
private struct SignatureOnCard: View {
  let strokes: [InkStroke]
  let isLit: Bool
  /// Kept free at the right, for the bin.
  var trailing: CGFloat = 14
  @Themed private var theme

  static let height: CGFloat = 62

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.large)
    SignatureShape(strokes: strokes)
      .fill(Palette.pen.color)
      .frame(width: 110, height: Self.height - 22)
      .padding(EdgeInsets(top: 11, leading: 14, bottom: 11, trailing: trailing))
      .background(isLit ? theme.lit() : Palette.paper.color, in: shape)
      .overlay { shape.strokeBorder(theme.paperOutline.color) }
      .contentShape(shape)
  }
}

/// One on the pad: a press on it uses it, and the bin beside the name, which is always in sight, deletes it.
private struct UsableSignature: View {
  let signature: KeptSignature
  let name: String
  let onUse: () -> Void
  let onDelete: () -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  private static let gap: CGFloat = 5

  var body: some View {
    let words = Words.current.signature
    Button(action: onUse) {
      SignatureOnCard(
        strokes: signature.strokes, isLit: isHovered || pose.contains(.hovered),
        trailing: Measure.press + 2 * Self.gap)
    }
    .buttonStyle(.plain)
    .focused($isFocused)
    .focusEffectDisabled()
    .focusRing(isFocused, corner: Corner.large, on: .paper)
    .onHover { isHovered = $0 }
    .onDeleteCommand(perform: onDelete)
    .accessibilityLabel(name)
    .accessibilityAction(named: words.delete, onDelete)
    .overlay(alignment: .trailing) {
      QuietButton(
        name: "\(words.delete), \(name)", help: words.delete,
        size: CGSize(width: Measure.press, height: Measure.press), ground: .paper, action: onDelete
      ) {
        Icon(.delete, size: 14).foregroundStyle(theme.paperSoft.color)
      }
      .padding(.trailing, Self.gap)
    }
    .animation(theme.animation(.hover), value: isHovered)
    .contextMenu { Button(words.delete, action: onDelete) }
  }
}
