import AppKit
import SwiftUI

/// What can be done at once about something in the last look. Pages have the numbers that the last look calls them by.
public enum LookStep: Hashable, Sendable {
  /// To the first blank that is still empty.
  case fillIn(count: Int)
  /// To the first question without an answer.
  case answer(count: Int)
  /// Does what *Sign* in the margin does.
  case sign
  /// To the first line that isn't signed, and nothing is signed by it.
  case lines
  /// Blacks out the places that can still be read, and makes the copy again.
  case blackOut
  /// The same without a page.
  case leaveOut(page: Int)
  case show(page: Int)
}

/// One line of what the app read back from the copy.
public struct LookRow: Identifiable, Equatable, Sendable {
  public var label: String
  public var value: String
  /// More about it, quietly under the value.
  public var second: String?
  /// This isn't what the person asked for, or is still waiting for them.
  public var needsLook: Bool
  /// Where a press on it leads. Nil if there is no such place.
  public var step: LookStep?

  public var id: String { label }

  public init(
    _ label: String, _ value: String, second: String? = nil, needsLook: Bool = false, step: LookStep? = nil
  ) {
    self.step = step
    self.label = label
    self.value = value
    self.second = second
    self.needsLook = needsLook
  }

  /// Something that takes a whole sentence to say, over all of the line.
  public static func sentence(_ text: String, needsLook: Bool, step: LookStep? = nil) -> LookRow {
    LookRow(text, "", needsLook: needsLook, step: step)
  }

  /// What VoiceOver says: *Signed, Page 2, as Tenant. Not signed: Landlord.*
  var spoken: String {
    let row = ([label, value].filter { !$0.isEmpty } + (needsLook ? [Words.current.look.needsLook] : []))
      .joined(separator: ", ")
    return second.map { "\(row). \($0)." } ?? row
  }
}

/// What the copy is called.
public struct LookName: Equatable, Sendable {
  /// What the name of the document says that is blacked out in it, if anything.
  public var says: [String]
  /// What the copy is called, as somebody typed it.
  public var text: String
  /// What it is called if nothing is typed.
  public var proposed: String
  /// What is typed says something that is blacked out as well.
  public var stillSays: [String]

  public init(says: [String], text: String, proposed: String, stillSays: [String]) {
    self.says = says
    self.text = text
    self.proposed = proposed
    self.stillSays = stillSays
  }

  /// A name as somebody typed it, without the ending of the file. It gets that anyway, and many type it out of habit.
  public static func withoutEnding(_ typed: String) -> String {
    var name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    while name.lowercased().hasSuffix(NameLine.ending) {
      name = name.dropLast(NameLine.ending.count).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return name
  }
}

/// How the copy stands.
public enum LookState: Equatable, Sendable {
  /// The copy is being made and read back.
  case working
  case ready([LookRow])
  /// The person left something undone, and may have meant to. The first step is what the large button does.
  case attention([LookRow], message: String, steps: [LookStep])
  /// There is no copy. `canRetry` is true only if the same pages may work the next time, and `step` is what would help.
  case failed(message: String, canRetry: Bool, step: LookStep?)
}

/// How far a copy is that takes a while.
public struct LookProgress: Equatable, Sendable {
  public enum Step: Sendable {
    /// Looking on the pages for the words that are blacked out.
    case finding
    case making
    /// The copy is finished, and is being read back.
    case reading
  }

  public var step: Step
  public var page: Int
  public var count: Int
  /// Of all that has to be done, from 0 to 1.
  public var part: Double

  public init(_ step: Step, page: Int, of count: Int, part: Double) {
    self.step = step
    self.page = page
    self.count = count
    self.part = part
  }
}

/// The last look before sending. It lies where the margin lies and looks like it, so that one sees the pages that go out
/// and what is said about them beside each other.
public struct LastLook: View {
  /// As wide as the margin, but with room for two buttons beside each other.
  public nonisolated static func width(besideMargin margin: CGFloat) -> CGFloat { max(margin, 340) }

  /// What the person came for. It gets the large button and the Return key.
  public enum Aim: Sendable {
    case send, save, print
  }

  private let margin: CGFloat
  private let paperTop: CGFloat
  private let above: CGFloat?
  private let state: LookState
  private let aim: Aim
  private let progress: LookProgress?
  private let lines: [String]
  private let name: LookName?
  private let problem: Words.Saying?
  private let isSaving: Bool
  private let saysSaving: Bool
  private let folder: String?
  private let asksEachTime: Bool
  private let onAskFolder: () -> Void
  private let onSend: (NSView?) -> Void
  private let onSave: () -> Void
  private let onSaveInFolder: () -> Void
  private let onPrint: () -> Void
  private let onRetry: () -> Void
  private let onName: (String) -> Void
  private let onStep: (LookStep) -> Void
  private let onClose: () -> Void

  @Themed private var theme
  /// While a name is typed, Return takes it. It must never press the large button as well.
  @State private var isNaming = false

  /// - Parameters:
  ///   - margin: How wide the margin is in this window. Everything is as large as there.
  ///   - paperTop: Where the paper beside it starts, from its own top.
  ///   - progress: Nil until it has taken long enough to say so.
  ///   - lines: What the rows of the finished list are called, so that nothing moves under the pointer.
  ///   - name: What the copy is called. Nil if it doesn't become a file.
  ///   - problem: Why the copy couldn't leave. It is still here, and can be saved or sent in another way.
  ///   - isSaving: The copy is being written into a file, and can't go another way until that is done.
  ///   - saysSaving: That takes so long that it is said.
  ///   - above: If it stands alone, as the margin does where it has no room beside the paper, how much further up it
  ///     begins than what lies on it. It has no corners then: it goes from the top to the foot of the window.
  ///   - folder: What the folder is called that finished PDFs go to. Nil if there is none.
  ///   - asksEachTime: The person chose to say where each copy goes. A quiet line under the buttons asks once more
  ///     whether they should go into one folder, with `onAskFolder`.
  ///   - onSend: The ways to send it are shown as a list at the button, which is this view.
  ///   - onSave: Ask for a name and a place.
  ///   - onSaveInFolder: Save it in the folder at once.
  ///   - onRetry: Make the copy again, after it failed.
  ///   - onName: The copy gets another name.
  ///   - onStep: Do what a button or a row offers.
  ///   - onClose: Back to the page, also with Escape.
  public init(
    margin: CGFloat = Measure.margin, paperTop: CGFloat = 0, above: CGFloat? = nil, state: LookState, aim: Aim = .send,
    progress: LookProgress? = nil, lines: [String] = [], name: LookName? = nil, problem: Words.Saying? = nil,
    isSaving: Bool = false, saysSaving: Bool = false,
    folder: String? = nil, asksEachTime: Bool = false, onAskFolder: @escaping () -> Void = {},
    onSend: @escaping (NSView?) -> Void, onSave: @escaping () -> Void,
    onSaveInFolder: @escaping () -> Void = {}, onPrint: @escaping () -> Void = {},
    onRetry: @escaping () -> Void, onName: @escaping (String) -> Void = { _ in },
    onStep: @escaping (LookStep) -> Void = { _ in }, onClose: @escaping () -> Void
  ) {
    self.margin = margin
    self.paperTop = paperTop
    self.above = above
    self.state = state
    self.aim = aim
    self.progress = progress
    self.lines = lines
    self.name = name
    self.problem = problem
    (self.isSaving, self.saysSaving) = (isSaving, saysSaving)
    self.onSend = onSend
    self.folder = folder
    self.asksEachTime = asksEachTime
    self.onAskFolder = onAskFolder
    self.onSave = onSave
    self.onSaveInFolder = onSaveInFolder
    self.onPrint = onPrint
    self.onRetry = onRetry
    self.onName = onName
    self.onStep = onStep
    self.onClose = onClose
  }

  public var body: some View {
    ZStack(alignment: .topLeading) {
      MarginGround(paperTop: max(paperTop + (above ?? 0), -MarginGround.softness), grown: above == nil ? 0 : 1)
        .equatable()
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(.roundedAtRight(above == nil ? Corner.margin : 0))
        .padding(.top, above ?? 0)
    }
    .frame(width: Self.width(besideMargin: margin))
    .closes(onClose)
    .animation(theme.animation(.hover), value: state)
    .animation(theme.animation(.hover), value: problem)
    .animation(theme.animation(.hover), value: saysSaving)
    .environment(\.marginWidth, margin)
    .environment(\.colorScheme, .light)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityLabel(title)
    .onChange(of: problem) {
      guard let problem else { return }
      AccessibilityNotification.Announcement([problem.title, problem.detail].compactMap { $0 }.joined(separator: " "))
        .post()
    }
    .onChange(of: saysSaving) { if $1 { AccessibilityNotification.Announcement(title).post() } }
  }

  private var content: some View {
    LookContent(title: title, detail: detail, isUrgent: isUrgent, hasRows: hasRows, onClose: onClose) {
      rows
    } buttons: {
      buttons
    }
  }

  private var hasRows: Bool { if case .failed = state { false } else { true } }

  /// What went wrong, or what is to be done, is said as clearly as anything else on the margin.
  private var isUrgent: Bool {
    if saysSaving { return false }
    if problem != nil { return true }
    return switch state {
    case .working, .ready: false
    case .attention, .failed: true
    }
  }

  private var title: String {
    let words = Words.current.look
    if saysSaving { return words.savingTitle }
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
    if saysSaving { return words.saving }
    if let problem { return problem.detail ?? "" }
    return switch state {
    case .working: progress.map(words.progress) ?? words.working
    case .ready: words.ready
    case .attention(_, let message, _), .failed(let message, _, _): message
    }
  }

  @ViewBuilder private var rows: some View {
    VStack(spacing: 0) {
      // The line over the list says how far it is, once that takes a while.
      theme.margin.hairline.color.frame(height: 1)
        .overlay {
          if state == .working, let progress {
            MarginProgress(part: progress.part, name: Words.current.look.workingTitle)
              .frame(height: MarginProgress.height)
              .transition(.opacity)
          }
        }
        .animation(theme.animation(.hover), value: progress == nil)
      switch state {
      case .ready(let rows), .attention(let rows, _, _):
        // It can be changed, so it is in sight in the smallest window too. The other rows only say what is so.
        if let name { NameLine(name: name, onName: onName, onKeyboard: follow, onEscape: onClose) }
        ForEach(rows) { LookLine(row: $0, onStep: onStep) }
      case .working:
        if aim != .print, !lines.isEmpty { PendingLine(name: Words.current.look.name) }
        ForEach(lines, id: \.self) { PendingLine(name: $0) }
      case .failed:
        EmptyView()
      }
    }
  }

  private func follow(_ isTyping: Bool) {
    if isTyping { return isNaming = true }
    // The press that has ended it is still on its way.
    DispatchQueue.main.async { isNaming = false }
  }

  private var buttons: some View {
    let words = Words.current.look
    return VStack(spacing: 8) {
      switch state {
      case .working, .ready:
        ways(hasMain: true)
        if asksEachTime, folder == nil, aim != .print { folderLine.disabled(isSaving) }
      case .attention(_, _, let steps):
        // The way back is the cross, and the large button is the way on.
        ForEach(steps, id: \.self) { step in button(for: step, isMain: step == steps.first) }
        ways(hasMain: steps.isEmpty)
      case .failed(_, let canRetry, let step):
        if canRetry {
          MarginButton(
            words.tryAgain, kind: .deep, size: .large, key: .main, fillsWidth: true, casts: CastShadow.next,
            action: onRetry)
        } else if let step {
          button(for: step, isMain: true)
        } else {
          // Nothing here would help, and there is always something to press.
          MarginButton(
            words.goBack, kind: .deep, size: .large, key: .main, fillsWidth: true, casts: CastShadow.next,
            action: onClose)
        }
      }
    }
  }

  private func button(for step: LookStep, isMain: Bool) -> some View {
    LookButton(name: Words.current.look.step(step), isMain: isMain, takesReturn: !isNaming, fillsWidth: true) { _ in
      onStep(step)
    }
    .disabled(isSaving)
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

  /// Nothing can go out before the copy is there, nor while it is being saved.
  private var isBusy: Bool { state == .working || isSaving }

  /// The ways out, first the one that the person came for. With a folder there are two for saving, beside each other.
  /// While the copy is made, *Cancel* stands where the last of them will be.
  @ViewBuilder private func ways(hasMain: Bool) -> some View {
    if let folder, aim != .print {
      if aim == .save { savingWays(folder, hasMain: hasMain) }
      if aim == .save, state == .working {
        cancel(fillsWidth: true)
      } else {
        button(for: .send, isMain: hasMain && aim == .send, isAnyway: !hasMain, fillsWidth: true).disabled(isBusy)
      }
      if aim == .send { savingWays(folder, hasMain: false) }
    } else {
      if hasMain {
        HStack(spacing: 8) {
          button(for: aim, isMain: true, fillsWidth: true).disabled(isBusy)
          if state == .working {
            cancel(fillsWidth: false)
          } else if let otherAim {
            button(for: otherAim).disabled(isBusy)
          }
        }
      } else {
        // With larger text they don't fit beside each other, and what is said there is never cut off.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) { waysAnyway }
          VStack(spacing: 8) { waysAnyway }
        }
      }
    }
  }

  @ViewBuilder private var waysAnyway: some View {
    button(for: aim, isAnyway: true, fillsWidth: true).disabled(isBusy)
    if let otherAim { button(for: otherAim, isAnyway: true, fillsWidth: true).disabled(isBusy) }
  }

  private func savingWays(_ folder: String, hasMain: Bool) -> some View {
    let words = Words.current.finished
    return HStack(spacing: 8) {
      LookButton(name: words.saveIn(folder), isMain: hasMain, takesReturn: !isNaming, fillsWidth: true) { _ in
        onSaveInFolder()
      }
      .disabled(isBusy)
      // A long name is cut off.
      .help(words.saveIn(folder))
      // However long that is, this one is always whole.
      if aim == .send, state == .working {
        cancel(fillsWidth: false).fixedSize()
      } else {
        LookButton(name: words.saveAs, isMain: false, fillsWidth: false) { _ in onSave() }.disabled(isBusy).fixedSize()
      }
    }
  }

  private func cancel(fillsWidth: Bool) -> some View {
    LookButton(name: Words.current.margin.cancel, isMain: false, fillsWidth: fillsWidth) { _ in onClose() }
  }

  /// Quiet, because it isn't what the person came for.
  private var folderLine: some View {
    let words = Words.current.finished
    return QuietButton(name: words.keepInOne, help: "", size: CGSize(width: 28, height: 28), ground: .warm) {
      onAskFolder()
    } label: {
      Text(words.keepInOne)
        .font(theme.font(.second))
        .foregroundStyle(theme.margin.soft.color)
        .padding(.horizontal, 8)
    }
    .padding(.top, 2)
  }

  @ViewBuilder private func button(
    for aim: Aim, isMain: Bool = false, isAnyway: Bool = false, fillsWidth: Bool = false
  ) -> some View {
    let words = Words.current.look
    let name =
      switch aim {
      case .send: isAnyway ? words.sendAnyway : words.send
      case .save: isAnyway ? words.saveAnyway : words.save
      case .print: isAnyway ? words.printAnyway : words.print
      }
    LookButton(
      name: name, isMain: isMain, takesReturn: !isNaming, fillsWidth: isMain || fillsWidth, isClose: isAnyway
    ) { place in
      switch aim {
      case .send: onSend(place)
      case .save: onSave()
      case .print: onPrint()
      }
    }
  }
}

/// The head, the rows and the buttons, in the places that everything on the margin has.
private struct LookContent<Rows: View, Buttons: View>: View {
  let title: String
  let detail: String
  let isUrgent: Bool
  let hasRows: Bool
  let onClose: () -> Void
  @ViewBuilder let rows: Rows
  @ViewBuilder let buttons: Buttons
  @Themed private var theme

  private static var trailing: CGFloat { Measure.noteTrailing + 2 }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        MarginTitle(title: title, detail: "")
          .padding(.trailing, Measure.press - 4)
          .accessibilityAddTraits(.isHeader)
        Text(detail)
          .font((isUrgent ? theme.font(.name) : .system(size: 12.5 * theme.textScale)).monospacedDigit())
          .foregroundStyle((isUrgent ? theme.margin.text : theme.margin.soft).color)
          .lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
          .contentTransition(.opacity)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Self.trailing)
      .fixedSize(horizontal: false, vertical: true)
      .layoutPriority(1)
      if hasRows {
        // In a low window they scroll, so that the buttons are always there and nothing is left out.
        ViewThatFits(in: .vertical) {
          inside(rows)
          LookScroller { inside(rows) }
        }
        .padding(.top, 18)
      }
      Spacer(minLength: 0)
      inside(buttons)
        .padding(.top, 14)
        .padding(.bottom, 20)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
    }
    .overlay(alignment: .topTrailing) {
      // The way back, whatever it says and while it still works. The sign in the head of the margin has the same place.
      QuietButton(
        name: Words.current.general.close, size: CGSize(width: Measure.press, height: Measure.press), ground: .warm,
        action: onClose
      ) {
        Icon(.close, size: 14).foregroundStyle(theme.margin.soft.color)
      }
      .padding(.top, MarginTitle.top)
      .padding(.trailing, Measure.noteCross - Measure.press / 2)
    }
  }

  private func inside(_ part: some View) -> some View {
    part.padding(.leading, Measure.noteLeading).padding(.trailing, Self.trailing)
  }
}

/// A button that knows where it is, for a list that opens at it. Each has a place of its own, also while one takes the
/// place of another.
private struct LookButton: View {
  let name: String
  let isMain: Bool
  var takesReturn = true
  let fillsWidth: Bool
  /// It shares its line with one whose words are as long.
  var isClose = false
  let action: (NSView?) -> Void
  @State private var anchor = MenuAnchor()

  var body: some View {
    MarginButton(
      name, kind: isMain ? .deep : .outlineOnMargin, size: .large, key: isMain && takesReturn ? .main : nil,
      fillsWidth: fillsWidth,
      isClose: isClose, casts: isMain ? CastShadow.next : []
    ) {
      action(anchor.view)
    }
    .background { MenuAnchorView(anchor: anchor) }
  }
}
