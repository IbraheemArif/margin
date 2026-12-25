import SwiftUI

/// What someone asked the app to forget.
public enum ForgetRequest: Equatable, Sendable {
  /// - Parameters:
  ///   - isOpen: It is shown in a window, which is empty afterwards.
  ///   - otherWork: How many other pieces of work on the same PDF go with it.
  case document(name: String, isOpen: Bool = false, otherWork: Int = 0)
  /// What can't be opened any more.
  case setAside
  /// - Parameters:
  ///   - open: How many of the documents are.
  ///   - hasSetAside: Something else is there that can't be opened any more.
  ///   - isClosed: What was saved can't be opened right now, so nobody knows how much it is.
  ///   - folder: The one that finished PDFs go to, if there is one. Only which it is goes.
  case everything(
    documents: Int, signatures: Int, details: Int, open: Int = 0, hasSetAside: Bool = false, isClosed: Bool = false,
    folder: String? = nil)
  /// One that is kept for signing, as it was drawn.
  case signature([InkStroke])

  var question: String {
    let words = Words.current.settings
    return switch self {
    case .document(let name, _, _): words.forgetQuestion(name)
    case .setAside: words.forgetSetAsideQuestion
    case .everything: words.everythingQuestion
    case .signature: words.signatureQuestion
    }
  }

  var goes: [String] {
    let words = Words.current.settings
    return switch self {
    case .document(_, _, let others):
      words.forgetDocumentGoes + (others > 0 ? [words.forgetOtherWork(others)] : [])
    case .setAside: words.forgetSetAsideGoes
    case .everything(let documents, let signatures, let details, _, let hasSetAside, let isClosed, let folder):
      (isClosed ? [words.everythingClosed] : []) + words.everythingGoes(documents, signatures, details)
        + (hasSetAside ? [words.setAside] : []) + (folder == nil ? [] : [Words.current.finished.goes])
    case .signature: [words.signatureGoes]
    }
  }

  var stays: String {
    let words = Words.current.settings
    return switch self {
    case .document(_, let isOpen, _): words.forgetDocumentStays(isOpen)
    case .setAside: words.forgetSetAsideStays
    case .everything(_, _, _, let open, _, _, let folder):
      ([folder.map(Words.current.finished.stays)] + [words.everythingStays(open)]).compactMap { $0 }
        .joined(separator: " ")
    case .signature: words.signatureStays
    }
  }

  var button: String { signature == nil ? Words.current.settings.forget : Words.current.signature.delete }

  /// Shown in the question, so that nobody deletes another one than they mean.
  var signature: [InkStroke]? { if case .signature(let strokes) = self { strokes } else { nil } }
}

/// Asks before something is really deleted, and lists exactly what goes.
public struct ForgetSheet: View {
  public static let width: CGFloat = 400

  private let request: ForgetRequest
  private let onForget: () -> Void
  private let onCancel: () -> Void

  @Themed private var theme

  public init(request: ForgetRequest, onForget: @escaping () -> Void, onCancel: @escaping () -> Void) {
    self.request = request
    self.onForget = onForget
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current
    VStack(alignment: .leading, spacing: 16) {
      Text(request.question)
        .font(Font(DisplayFont.font(size: 27 * theme.displayScale)))
        .tracking(27 * DisplayType.margin.tracking)
        .foregroundStyle(Palette.ink.color)
        .lineLimit(2)
        .truncationMode(.middle)
        .accessibilityAddTraits(.isHeader)
      if let signature = request.signature {
        SignatureShape(strokes: signature, isLeading: true)
          .fill(Palette.pen.color)
          .frame(height: 56)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
          .accessibilityElement()
          .accessibilityLabel(words.signature.pad)
          .accessibilityAddTraits(.isImage)
      }
      VStack(alignment: .leading, spacing: 0) {
        Text(words.settings.goes)
          .font(theme.font(.second))
          .foregroundStyle(theme.paperSoft.color)
          .padding(.bottom, 8)
        theme.paperLine.color.frame(height: 1)
        ForEach(request.goes, id: \.self) { item in
          Text(item)
            .font(theme.font(.value))
            .foregroundStyle(Palette.ink.color)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
        }
      }
      Text(request.stays)
        .font(theme.font(.body))
        .foregroundStyle(theme.paperSoft.color)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
      // Further apart than elsewhere, so that nobody presses the one and means the other.
      HStack(spacing: 20) {
        Spacer()
        MarginButton(words.general.cancel, kind: .outlineOnPaper, key: .cancel, action: onCancel)
        // Return does nothing here. Something this final should be pressed on purpose.
        MarginButton(request.button, kind: .forGood, action: onForget)
      }
      .padding(.top, 2)
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: Self.width)
    .accessibilityAction(.escape, onCancel)
    .accessibilityLabel(request.question)
  }
}
