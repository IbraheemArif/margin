import AppKit
import SwiftUI

/// One line of what the app read back from the copy.
public struct LookRow: Identifiable, Equatable, Sendable {
  public var label: String
  public var value: String
  /// More about it, quietly under the value.
  public var second: String?
  /// This isn't what the person asked for, or is still waiting for them.
  public var needsLook: Bool

  public var id: String { label }

  public init(_ label: String, _ value: String, second: String? = nil, needsLook: Bool = false) {
    self.label = label
    self.value = value
    self.second = second
    self.needsLook = needsLook
  }

  /// Something that takes a whole sentence to say, over all of the line.
  public static func sentence(_ text: String, needsLook: Bool) -> LookRow { LookRow(text, "", needsLook: needsLook) }

  /// What VoiceOver says: *Signed, Page 2, as Tenant. Not signed: Landlord.*
  var spoken: String {
    let row = ([label, value].filter { !$0.isEmpty } + (needsLook ? [Words.current.look.needsLook] : []))
      .joined(separator: ", ")
    return second.map { "\(row). \($0)." } ?? row
  }
}

/// The name of the copy, if the document is called something that is blacked out in it.
public struct LookName: Equatable, Sendable {
  /// What the name of the document says.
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
}

/// How the copy stands.
public enum LookState: Equatable, Sendable {
  /// The copy is being made and read back.
  case working
  case ready([LookRow])
  /// Something in the copy isn't as asked. `canSend` is true when that is only something the person left undone.
  case attention([LookRow], message: String, canSend: Bool)
  /// There is no copy. `canRetry` is true only if the same pages may work the next time, and `hasPlace` if there is a
  /// page to look at because of it.
  case failed(message: String, canRetry: Bool, hasPlace: Bool)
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
  private let lines: Int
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
  private let onShow: () -> Void
  private let onClose: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - margin: How wide the margin is in this window. Everything is as large as there.
  ///   - paperTop: Where the paper beside it starts, from its own top.
  ///   - progress: Nil until it has taken long enough to say so.
  ///   - lines: How many rows the finished list will have, so that nothing moves under the pointer.
  ///   - name: Nil if there is nothing to say about what the copy is called.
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
  ///   - onShow: Go to the page because of which there is no copy.
  ///   - onClose: Back to the page, also with Escape.
  public init(
    margin: CGFloat = Measure.margin, paperTop: CGFloat = 0, above: CGFloat? = nil, state: LookState, aim: Aim = .send,
    progress: LookProgress? = nil, lines: Int = 6, name: LookName? = nil, problem: Words.Saying? = nil,
    isSaving: Bool = false, saysSaving: Bool = false,
    folder: String? = nil, asksEachTime: Bool = false, onAskFolder: @escaping () -> Void = {},
    onSend: @escaping (NSView?) -> Void, onSave: @escaping () -> Void,
    onSaveInFolder: @escaping () -> Void = {}, onPrint: @escaping () -> Void = {},
    onRetry: @escaping () -> Void, onName: @escaping (String) -> Void = { _ in }, onShow: @escaping () -> Void = {},
    onClose: @escaping () -> Void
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
    self.onShow = onShow
    self.onClose = onClose
  }

  public var body: some View {
    ZStack(alignment: .topLeading) {
      MarginGround(paperTop: max(paperTop + (above ?? 0), -MarginGround.softness), stands: above != nil).equatable()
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
    LookContent(title: title, detail: detail, hasRows: hasRows, onClose: onClose) {
      rows
    } buttons: {
      buttons
    }
  }

  private var hasRows: Bool { if case .failed = state { false } else { true } }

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
        // It asks for something, so it is in sight in the smallest window too. The other rows only say what is so.
        if let name { NameLine(name: name, onName: onName, onEscape: onClose) }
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
        ways(hasMain: true)
        if asksEachTime, folder == nil, aim != .print { folderLine.disabled(isSaving) }
      case .attention(_, _, let canSend):
        goBack(isMain: true)
        if canSend { ways(hasMain: false) }
      case .failed(_, let canRetry, let hasPlace):
        HStack(spacing: 8) {
          if canRetry {
            MarginButton(words.tryAgain, kind: .deep, size: .large, key: .main, fillsWidth: true, action: onRetry)
          } else if hasPlace {
            MarginButton(words.show, kind: .deep, size: .large, key: .main, fillsWidth: true, action: onShow)
          }
          goBack(isMain: !canRetry && !hasPlace)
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
      HStack(spacing: 8) {
        button(for: aim, isMain: hasMain, isAnyway: !hasMain, fillsWidth: true).disabled(isBusy)
        if state == .working {
          cancel(fillsWidth: false)
        } else if let otherAim {
          button(for: otherAim, isAnyway: !hasMain, fillsWidth: !hasMain).disabled(isBusy)
        }
      }
    }
  }

  private func savingWays(_ folder: String, hasMain: Bool) -> some View {
    let words = Words.current.finished
    return HStack(spacing: 8) {
      LookButton(name: words.saveIn(folder), isMain: hasMain, fillsWidth: true) { _ in onSaveInFolder() }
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

  private func goBack(isMain: Bool) -> some View {
    MarginButton(
      Words.current.look.goBack, kind: isMain ? .deep : .outlineOnMargin, size: .large, key: isMain ? .main : nil,
      fillsWidth: isMain, casts: isMain ? CastShadow.next : [], action: onClose)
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

/// The head, the rows and the buttons, in the places that everything on the margin has.
private struct LookContent<Rows: View, Buttons: View>: View {
  let title: String
  let detail: String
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
          .font(.system(size: 12.5 * theme.textScale).monospacedDigit())
          .foregroundStyle(theme.margin.soft.color)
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
          ScrollView(.vertical) { inside(rows) }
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
  let fillsWidth: Bool
  let action: (NSView?) -> Void
  @State private var anchor = MenuAnchor()

  var body: some View {
    MarginButton(
      name, kind: isMain ? .deep : .outlineOnMargin, size: .large, key: isMain ? .main : nil, fillsWidth: fillsWidth,
      casts: isMain ? CastShadow.next : []
    ) {
      action(anchor.view)
    }
    .background { MenuAnchorView(anchor: anchor) }
  }
}

/// What the document is called says something that is blacked out, so the copy is called something else, and one can say
/// what.
private struct NameLine: View {
  let name: LookName
  let onName: (String) -> Void
  let onEscape: () -> Void
  @Themed private var theme
  @FocusState private var isFocused: Bool

  var body: some View {
    let words = Words.current.look
    let isClean = name.stillSays.isEmpty
    VStack(alignment: .leading, spacing: 8) {
      Text(isClean ? words.nameSays(name.says) : words.nameStillSays(name.stillSays))
        .font(theme.font(isClean ? .body : .flaggedValue))
        .foregroundStyle((isClean ? theme.margin.soft : theme.margin.rust).color)
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
      MarginField(
        name: words.nameOfCopy, text: Binding(get: { name.text }, set: { onName($0) }), hint: name.proposed,
        ending: ".pdf",
        onSubmit: { isFocused = false }, onEscape: onEscape
      )
      .focused($isFocused)
    }
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .animation(theme.animation(.hover), value: isClean)
    .accessibilityElement(children: .contain)
    .onChange(of: name.stillSays) { _, says in
      if !says.isEmpty { AccessibilityNotification.Announcement(words.nameStillSays(says)).post() }
    }
  }
}

private struct LookLine: View {
  let row: LookRow
  @Themed private var theme

  var body: some View {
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
    .padding(.vertical, 10)
    .frame(minHeight: theme.line(38))
    .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(row.spoken)
    .accessibilityAddTraits(.isStaticText)
  }

  private var sentence: some View {
    Text(row.label)
      .font(theme.font(row.needsLook ? .flaggedValue : .body))
      .foregroundStyle((row.needsLook ? theme.margin.rust : theme.margin.soft).color)
      .lineSpacing(2)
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
    .foregroundStyle(theme.margin.hairline.color)
    .frame(height: theme.line(38))
    .overlay(alignment: .bottom) { theme.margin.hairline.color.frame(height: 1).offset(y: 1) }
    .padding(.bottom, 1)
    .accessibilityHidden(true)
  }
}
