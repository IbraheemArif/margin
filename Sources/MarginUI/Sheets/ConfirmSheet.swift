import SwiftUI

/// What someone asked the app to forget.
public enum ForgetRequest: Equatable, Sendable {
  /// - Parameter isOpen: It is shown in a window, which is empty afterwards.
  case document(name: String, isOpen: Bool = false)
  /// - Parameter open: How many of the documents are.
  case everything(documents: Int, signatures: Int, details: Int, open: Int = 0)
  /// One that is kept for signing.
  case signature

  var question: String {
    let words = Words.current.settings
    return switch self {
    case .document(let name, _): words.forgetQuestion(name)
    case .everything: words.everythingQuestion
    case .signature: words.signatureQuestion
    }
  }

  var goes: [String] {
    let words = Words.current.settings
    return switch self {
    case .document: words.forgetDocumentGoes
    case .everything(let documents, let signatures, let details, _):
      words.everythingGoes(documents, signatures, details)
    case .signature: [words.signatureGoes]
    }
  }

  var stays: String {
    let words = Words.current.settings
    return switch self {
    case .document(_, let isOpen): words.forgetDocumentStays(isOpen)
    case .everything(_, _, _, let open): words.everythingStays(open)
    case .signature: words.signatureStays
    }
  }

  var button: String { self == .signature ? Words.current.signature.delete : Words.current.settings.forget }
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
      HStack(spacing: 8) {
        Spacer()
        MarginButton(words.general.cancel, kind: .outlineOnPaper, key: .cancel, action: onCancel)
        // Return does nothing here. Something this final should be pressed on purpose.
        MarginButton(request.button, kind: .deep, action: onForget)
      }
      .padding(.top, 2)
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: Self.width)
    .accessibilityAction(.escape, onCancel)
    .accessibilityLabel(request.question)
  }
}
