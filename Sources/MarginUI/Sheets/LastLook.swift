import AppKit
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
  /// There is no copy. `canRetry` is true only if the same pages may work the next time.
  case failed(message: String, canRetry: Bool)
}

/// How far a copy is that takes a while.
public struct LookProgress: Equatable, Sendable {
  public var page: Int
  public var count: Int
  /// The copy is finished, and is being read back.
  public var isReading: Bool

  public init(page: Int, of count: Int, isReading: Bool) {
    self.page = page
    self.count = count
    self.isReading = isReading
  }
}

/// The last look before sending. It comes down from the button that opened it.
public struct LastLook: View {
  public static let width: CGFloat = 372
  private static let side: CGFloat = 28

  /// What the person came for. It gets the large button and the Return key.
  public enum Aim: Sendable {
    case send, save, print
  }

  private let state: LookState
  private let aim: Aim
  private let progress: LookProgress?
  private let lines: Int
  private let problem: Words.Saying?
  private let isSaving: Bool
  private let onSend: (NSView?) -> Void
  private let onSave: () -> Void
  private let onPrint: () -> Void
  private let onRetry: () -> Void
  private let onClose: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - progress: Nil until it has taken long enough to say so.
  ///   - lines: How many rows the finished slip will have, so that it doesn't grow under the pointer.
  ///   - problem: Why the copy couldn't leave. It is still here, and can be saved or sent in another way.
  ///   - isSaving: The copy is being written into a file, and can't go another way until that is done.
  ///   - onSend: The ways to send it are shown as a list at the button, which is this view.
  ///   - onRetry: Make the copy again, after it failed.
  ///   - onClose: Back to the page, also with Escape.
  public init(
    state: LookState, aim: Aim = .send, progress: LookProgress? = nil, lines: Int = 6, problem: Words.Saying? = nil,
    isSaving: Bool = false, onSend: @escaping (NSView?) -> Void, onSave: @escaping () -> Void,
    onPrint: @escaping () -> Void = {},
    onRetry: @escaping () -> Void, onClose: @escaping () -> Void
  ) {
    self.state = state
    self.aim = aim
    self.progress = progress
    self.lines = lines
    self.problem = problem
    self.isSaving = isSaving
    self.onSend = onSend
    self.onSave = onSave
    self.onPrint = onPrint
    self.onRetry = onRetry
    self.onClose = onClose
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      SheetHeading(title: title, detail: detail, type: .slip, spacing: 7)
        .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
      if case .failed = state {
        EmptyView()
      } else {
        // In a low window they scroll, so that the buttons are always there and nothing is left out.
        ViewThatFits(in: .vertical) {
          rows
          // The scroller lies in the edge of the slip, and not on the numbers.
          ScrollView(.vertical) {
            rows.frame(width: Self.width - 2 * Self.side).frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.trailing, 6 - Self.side)
        }
      }
      buttons.fixedSize(horizontal: false, vertical: true).layoutPriority(1)
    }
    .padding(EdgeInsets(top: 28, leading: Self.side, bottom: 20, trailing: Self.side))
    .overlay(alignment: .topTrailing) {
      // The way back, whatever the slip says and while it still works.
      QuietButton(
        name: Words.current.general.close, size: CGSize(width: 28, height: 28), ground: .paper, action: onClose
      ) {
        Icon(.close, size: 14).foregroundStyle(theme.paperSoft.color)
      }
      .padding(12)
    }
    .sheetCard(width: Self.width)
    .closes(onClose)
    .animation(theme.animation(.hover), value: state)
    .animation(theme.animation(.hover), value: problem)
    .animation(theme.animation(.hover), value: isSaving)
    .accessibilityLabel(title)
    .onChange(of: problem) {
      guard let problem else { return }
      AccessibilityNotification.Announcement([problem.title, problem.detail].compactMap { $0 }.joined(separator: " "))
        .post()
    }
    .onChange(of: isSaving) { if $1 { AccessibilityNotification.Announcement(title).post() } }
  }

  /// Grows out of the button that opened it, or only fades.
  public static func transition(_ theme: Theme) -> AnyTransition {
    theme.reducesMotion
      ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: UnitPoint(x: 0.82, y: 0)))
  }

  private var title: String {
    let words = Words.current.look
    if isSaving { return words.savingTitle }
    if let problem { return problem.title }
    return switch state {
    case .working: words.workingTitle
    case .ready: words.title
    case .attention: words.attentionTitle
    case .failed: words.failedTitle
    }
  }

  private var detail: String {
    let words = Words.current.look
    if isSaving { return words.saving }
    if let problem { return problem.detail ?? "" }
    return switch state {
    case .working: progress.map(words.progress) ?? words.working
    case .ready: words.ready
    case .attention(_, let message, _), .failed(let message, _): message
    }
  }

  @ViewBuilder private var rows: some View {
    VStack(spacing: 0) {
      theme.paperLine.color.frame(height: 1)
      switch state {
      case .ready(let rows), .attention(let rows, _, _):
        ForEach(rows) { LookLine(row: $0) }
      case .working:
        ForEach(0..<lines, id: \.self) { PendingLine(index: $0) }
      case .failed:
        EmptyView()
      }
    }
  }

  private var buttons: some View {
    let words = Words.current.look
    return VStack(spacing: 8) {
      switch state {
      case .working, .ready:
        HStack(spacing: 8) {
          button(for: aim, isMain: true)
          if let otherAim { button(for: otherAim) }
        }
        .disabled(state == .working || isSaving)
      case .attention(_, _, let canSend):
        goBack(isMain: true)
        if canSend {
          HStack(spacing: 8) {
            button(for: aim, isAnyway: true, fillsWidth: true)
            if let otherAim { button(for: otherAim, isAnyway: true, fillsWidth: true) }
          }
          .disabled(isSaving)
        }
      case .failed(_, let canRetry):
        HStack(spacing: 8) {
          if canRetry {
            MarginButton(words.tryAgain, kind: .deep, size: .large, key: .main, fillsWidth: true, action: onRetry)
          }
          goBack(isMain: !canRetry)
        }
      }
    }
  }
}

extension LastLook {
  /// Whoever came to send a copy may keep it as a file instead, and the other way round.
  private var otherAim: Aim? {
    switch aim {
    case .send: .save
    case .save: .send
    case .print: nil
    }
  }

  private func goBack(isMain: Bool) -> some View {
    MarginButton(
      Words.current.look.goBack, kind: isMain ? .deep : .outlineOnPaper, size: .large, key: isMain ? .main : nil,
      fillsWidth: isMain, action: onClose)
  }

  @ViewBuilder private func button(
    for aim: Aim, isMain: Bool = false, isAnyway: Bool = false, fillsWidth: Bool = false
  ) -> some View {
    let words = Words.current.look
    let name =
      switch aim {
      case .send: isAnyway ? words.sendAnyway : words.send
      case .save: words.save
      case .print: isAnyway ? words.printAnyway : words.print
      }
    LookButton(name: name, isMain: isMain, fillsWidth: isMain || fillsWidth) { place in
      switch aim {
      case .send: onSend(place)
      case .save: onSave()
      case .print: onPrint()
      }
    }
  }
}

/// A button that knows where it is, for a list that opens at it. Each has a place of its own, also while one takes the
/// place of another.
private struct LookButton: View {
  let name: String
  let isMain: Bool
  let fillsWidth: Bool
  let action: (NSView?) -> Void
  @State private var anchor = MenuAnchor()

  var body: some View {
    MarginButton(
      name, kind: isMain ? .deep : .outlineOnPaper, size: .large, key: isMain ? .main : nil, fillsWidth: fillsWidth
    ) {
      action(anchor.view)
    }
    .background { MenuAnchorView(anchor: anchor) }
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
        .fixedSize(horizontal: false, vertical: true)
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
