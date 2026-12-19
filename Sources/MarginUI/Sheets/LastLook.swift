import SwiftUI

/// One line of what the app read back from the copy.
public struct LookRow: Identifiable, Equatable, Sendable {
  public var label: String
  public var value: String
  /// This isn't what the person asked for, or is still waiting for them.
  public var needsLook: Bool

  public var id: String { label }

  public init(_ label: String, _ value: String, needsLook: Bool = false) {
    self.label = label
    self.value = value
    self.needsLook = needsLook
  }
}

/// How the copy stands.
public enum LookState: Equatable, Sendable {
  /// The copy is being made and read back.
  case working
  case ready([LookRow])
  /// Something in the copy isn't as asked. `canSend` is true when that is only something the person left undone.
  case attention([LookRow], message: String, canSend: Bool)
  case failed(message: String)
}

/// The last look before sending. It comes down from the button that opened it.
public struct LastLook: View {
  public static let width: CGFloat = 372

  /// What the person came for. It gets the large button and the Return key.
  public enum Aim: Sendable {
    case send, save, print
  }

  private let state: LookState
  private let aim: Aim
  private let onSend: () -> Void
  private let onSave: () -> Void
  private let onPrint: () -> Void
  private let onRetry: () -> Void
  private let onClose: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - onRetry: Make the copy again, after it failed.
  ///   - onClose: Back to the page, also with Escape.
  public init(
    state: LookState, aim: Aim = .send, onSend: @escaping () -> Void, onSave: @escaping () -> Void,
    onPrint: @escaping () -> Void = {}, onRetry: @escaping () -> Void,
    onClose: @escaping () -> Void
  ) {
    self.state = state
    self.aim = aim
    self.onSend = onSend
    self.onSave = onSave
    self.onPrint = onPrint
    self.onRetry = onRetry
    self.onClose = onClose
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      SheetHeading(title: title, detail: detail, type: .slip, spacing: 7)
      if case .failed = state {
        EmptyView()
      } else {
        rows
      }
      buttons
    }
    .padding(EdgeInsets(top: 28, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: Self.width)
    .closes(onClose)
    .animation(theme.animation(.hover), value: state)
    .accessibilityLabel(title)
  }

  /// Grows out of the button that opened it, or only fades.
  public static func transition(_ theme: Theme) -> AnyTransition {
    theme.reducesMotion
      ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: UnitPoint(x: 0.82, y: 0)))
  }

  private var title: String {
    let words = Words.current.look
    return switch state {
    case .working: words.workingTitle
    case .ready: words.title
    case .attention: words.attentionTitle
    case .failed: words.failedTitle
    }
  }

  private var detail: String {
    let words = Words.current.look
    return switch state {
    case .working: words.working
    case .ready: words.ready
    case .attention(_, let message, _), .failed(let message): message
    }
  }

  @ViewBuilder private var rows: some View {
    VStack(spacing: 0) {
      theme.paperLine.color.frame(height: 1)
      switch state {
      case .ready(let rows), .attention(let rows, _, _):
        ForEach(rows) { LookLine(row: $0) }
      case .working:
        // As many lines as the finished slip, so it doesn't grow under the pointer.
        ForEach(0..<6, id: \.self) { PendingLine(index: $0) }
      case .failed:
        EmptyView()
      }
    }
  }

  @ViewBuilder private var buttons: some View {
    let words = Words.current.look
    HStack(spacing: 8) {
      switch state {
      case .working, .ready:
        let isReady = state != .working
        MarginButton(name(of: aim), kind: .deep, size: .large, key: .main, fillsWidth: true, action: action(for: aim))
          .disabled(!isReady)
        if aim != .print {
          let other = aim == .send ? Aim.save : .send
          MarginButton(name(of: other), kind: .outlineOnPaper, size: .large, action: action(for: other))
            .disabled(!isReady)
        }
      case .attention(_, _, let canSend):
        MarginButton(words.goBack, kind: .deep, size: .large, key: .main, fillsWidth: true, action: onClose)
        if canSend {
          let name =
            switch aim {
            case .send: words.sendAnyway
            case .save: words.save
            case .print: words.printAnyway
            }
          MarginButton(name, kind: .outlineOnPaper, size: .large, action: action(for: aim))
        }
      case .failed:
        MarginButton(words.tryAgain, kind: .deep, size: .large, key: .main, fillsWidth: true, action: onRetry)
        MarginButton(words.goBack, kind: .outlineOnPaper, size: .large, action: onClose)
      }
    }
  }
}

extension LastLook {
  private func name(of aim: Aim) -> String {
    let words = Words.current.look
    return switch aim {
    case .send: words.send
    case .save: words.save
    case .print: words.print
    }
  }

  private func action(for aim: Aim) -> () -> Void {
    switch aim {
    case .send: onSend
    case .save: onSave
    case .print: onPrint
    }
  }
}

private struct LookLine: View {
  let row: LookRow
  @Themed private var theme

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 18) {
      Text(row.label)
        .font(theme.font(.body))
        .foregroundStyle(theme.paperSoft.color)
        .layoutPriority(1)
      Spacer(minLength: 0)
      Text(row.value)
        .font(theme.font(row.needsLook ? .flaggedValue : .value).monospacedDigit())
        .foregroundStyle((row.needsLook ? Palette.pencil : Palette.ink).color)
        .multilineTextAlignment(.trailing)
    }
    .padding(.vertical, 10)
    .frame(minHeight: theme.line(38))
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      ([row.label, row.value] + (row.needsLook ? [Words.current.look.needsLook] : [])).joined(separator: ", ")
    )
    .accessibilityAddTraits(.isStaticText)
  }
}

private struct PendingLine: View {
  let index: Int
  @Themed private var theme

  private static let widths: [(label: CGFloat, value: CGFloat)] = [
    (38, 44), (44, 48), (66, 34), (74, 34), (62, 112), (28, 140),
  ]

  var body: some View {
    let width = Self.widths[index % Self.widths.count]
    HStack {
      Capsule().frame(width: width.label, height: 7)
      Spacer()
      Capsule().frame(width: width.value, height: 7)
    }
    .foregroundStyle(theme.paperLine.color)
    .frame(height: theme.line(38))
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .accessibilityHidden(true)
  }
}
