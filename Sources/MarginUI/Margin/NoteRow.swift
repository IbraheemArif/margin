import SwiftUI

/// One note. `MarginColumn` places it.
struct NoteRow: View, Equatable {
  let note: MarginNote
  let isActive: Bool
  let height: CGFloat
  /// It points at its place on the page. Only one at a time does, or a long form would be full of arrows.
  var hasArrow = false
  var isChosen = false
  /// Some are chosen, so that a press chooses or lets go of this one as well.
  var isChoosing = false
  /// Somebody goes through the blanks, and only the one in hand has something to press.
  var isOnTheWay = false
  /// Replaces the second line when the note is shown from out of view.
  var detail: String?
  let onGo: () -> Void
  let onButton: () -> Void
  /// One of the others was chosen.
  var onChoose: (String) -> Void = { _ in }
  var onEditDetails: () -> Void = {}
  /// Nothing belongs there.
  var onIgnore: () -> Void = {}
  /// While going through: nothing belongs there, and the next one comes.
  var onLeave: () -> Void = {}
  /// What is there stays, and the next one comes.
  var onNext: () -> Void = {}
  var onChooseNote: (_ isRange: Bool) -> Void = { _ in }
  let onPoint: (Bool) -> Void

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  /// The closures only carry the note's name, so they never make a row different.
  nonisolated static func == (a: NoteRow, b: NoteRow) -> Bool {
    MainActor.assumeIsolated {
      a.note.looks(like: b.note) && a.isActive == b.isActive && a.height == b.height && a.detail == b.detail
        && a.isOnTheWay == b.isOnTheWay && a.hasArrow == b.hasArrow && a.isChosen == b.isChosen
        && a.isChoosing == b.isChoosing
    }
  }

  var body: some View {
    content
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, NoteMeasure.trailing(of: note))
      .frame(width: marginWidth, height: height)
      .background {
        if detail == nil {
          MarginLine(isHovered: isPointedAt, isActive: isActive || isChosen)
            .padding(.vertical, -Measure.noteSpacing / 2)
        }
      }
      .overlay(alignment: .leading) {
        if note.waits, detail == nil, isPointedAt || isChoosing {
          ChoiceMark(isChosen: isChosen) { onChooseNote(NSEvent.modifierFlags.contains(.shift)) }
            .accessibilityLabel(Words.current.margin.choose + ", " + note.title)
            // Clear of the ground of the note it chooses.
            .offset(x: -2)
            .transition(.opacity)
        } else if hasArrow {
          NoteArrow().offset(x: -13, y: -1).transition(.opacity)
        }
      }
      .overlay(alignment: .trailing) {
        if !note.isHeld, detail == nil, !isChoosing, isActive || isPointedAt, stop == nil {
          NoteCross(name: Words.current.margin.ignore, what: note.title, action: onIgnore)
            .transition(.opacity)
        }
      }
      .onHover {
        isHovered = $0
        onPoint($0)
      }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(theme.animation(.hover), value: isActive)
      .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var content: some View {
    if let stop, stop != .line { tall(stop) } else { row }
  }

  /// What is to be done at the blank in hand while going through.
  private var stop: MarginNote.Stop? {
    if case .stop(let stop) = note.kind, isActive, detail == nil { stop } else { nil }
  }

  private func tall(_ stop: MarginNote.Stop) -> some View {
    let room = NoteMeasure().buttons(for: stop, scale: theme.textScale, width: marginWidth ?? Measure.margin)
    let layout =
      room.isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoteMeasure.overStacked))
      : AnyLayout(HStackLayout(spacing: NoteMeasure.besideButton))
    return VStack(alignment: .leading, spacing: 0) {
      words(of: stop)
      layout { buttons(for: stop, isStacked: room.isStacked) }
        .frame(height: room.height)
        .padding(.top, NoteMeasure.overButtons)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func words(of stop: MarginNote.Stop) -> some View {
    Button(action: press) {
      VStack(alignment: .leading, spacing: 0) {
        lines
        // Here is where it will say what is typed.
        if stop == .bare { Color.clear.frame(height: theme.line(NoteMeasure.value)) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(MarginPlainStyle(corner: 3))
    .focusEffectDisabled()
    .onlyForTab()
    .wholeTitle(note.title)
    .accessibilityLabel(label)
    .accessibilityValue(state)
    .accessibilityHint(Words.current.margin.goHint)
    .accessibilityAddTraits(.isSelected)
    .overlay(alignment: .topTrailing) { others }
  }

  /// - Parameter isStacked: They stand under each other, each beginning under the name.
  @ViewBuilder private func buttons(for stop: MarginNote.Stop, isStacked: Bool) -> some View {
    let words = Words.current.margin
    switch stop {
    case .proposal(let value):
      MarginButton(words.use, kind: .deep, action: onButton)
        .onlyForTab()
        .help(words.useKey)
        .accessibilityLabel(words.useNamed(value, note.title))
      leaveEmpty
    case .bare:
      // Its word stands under the name.
      leaveEmpty.offset(x: -NoteMeasure.linkPadding)
    case .typed(_, let instead):
      MarginButton(words.goOn, kind: .deep, action: onNext).onlyForTab().help(words.goOnKey)
      if let instead {
        Button(action: onButton) { Text(words.useInstead(instead)).lineLimit(2).multilineTextAlignment(.leading) }
          .buttonStyle(MarginLinkStyle(padding: NoteMeasure.linkPadding, lines: 2))
          .focusEffectDisabled()
          .onlyForTab()
          .offset(x: isStacked ? -NoteMeasure.linkPadding : 0)
          .help(words.useInstead(instead))
          .accessibilityLabel(words.useNamed(instead, note.title))
      }
    case .question(let isTicked):
      MarginButton(words.goOn, kind: isTicked ? .deep : .outlineOnMargin, action: onNext).onlyForTab()
        .help(words.goOnKey)
      if !isTicked { leaveEmpty }
    case .line: EmptyView()
    }
  }

  private var leaveEmpty: some View {
    let words = Words.current.margin
    return Button(words.leaveEmpty, action: onLeave)
      .buttonStyle(MarginLinkStyle(padding: NoteMeasure.linkPadding))
      .focusEffectDisabled()
      .onlyForTab()
      .help(words.leaveEmptyKey)
      .accessibilityLabel(words.leaveEmptyNamed(note.title))
  }

  /// The others that were kept, in the line of the name.
  @ViewBuilder private var others: some View {
    if !note.others.isEmpty, detail == nil, !isOnTheWay || isActive, !isChoosing {
      KeptDetails(name: note.title, others: note.others, isSoft: !isActive, onChoose: onChoose, onEdit: onEditDetails)
        // Its middle is that of the name.
        .offset(y: (theme.line(NoteMeasure.label) - Measure.press) / 2)
    }
  }

  private var row: some View {
    HStack(spacing: NoteMeasure.gap) {
      Button(action: press) {
        lines
          .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(MarginPlainStyle(corner: 3))
      .focusEffectDisabled()
      .onlyForTab()
      // Only names that may be cut short need to be shown again.
      .wholeTitle(note.title)
      .accessibilityLabel(label)
      .accessibilityValue(state)
      .accessibilityHint(Words.current.margin.goHint)
      .accessibilityAddTraits(isActive ? .isSelected : [])
      .overlay(alignment: .topTrailing) { others }

      if let title = note.buttonTitle, !isChoosing && !isOnTheWay || !note.waits {
        Group {
          if isLink {
            // With a frame around each of them a long form would be a wall of buttons.
            Button(title, action: onButton)
              .buttonStyle(MarginLinkStyle(padding: 7))
              .focusEffectDisabled()
              .onlyForTab()
              .accessibilityLabel(buttonLabel)
          } else {
            MarginButton(title, kind: isActive ? .deep : .outlineOnMargin, size: .small, action: onButton)
              .onlyForTab()
              .accessibilityLabel(buttonLabel)
          }
        }
        .layoutPriority(1)
        // On one line with what it would put there, and not with the name over that.
        .offset(y: isLink ? 7 : 0)
      }
    }
  }

  /// With Shift or Command it is chosen, like a file in Finder.
  private func press() {
    let flags = NSEvent.modifierFlags
    guard note.waits, detail == nil, isChoosing || flags.contains(.shift) || flags.contains(.command) else {
      return onGo()
    }
    onChooseNote(flags.contains(.shift))
  }

  private var isPointedAt: Bool { isHovered || pose.contains(.hovered) }

  /// What was written there, or could be, is what one reads, and the name over it is small. At the foot of the margin it
  /// is the other way round, because the second line only says where it is.
  private var hasValue: Bool { detail == nil && second != nil }
  private var isLink: Bool { hasValue && note.waits && !isActive }
  private var isSmall: Bool { hasValue || detail == nil && note.waits }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(note.title)
        .font(theme.font(isSmall ? .second : .name))
        .foregroundStyle((isSmall ? soft : theme.margin.text).color)
        .lineLimit(isActive || !note.waits ? 2 : 1)
        .lineSpacing(0)
        .truncationMode(.tail)
        .multilineTextAlignment(.leading)
        .frame(
          minHeight: theme.line(hasValue || stop != nil && stop != .line ? NoteMeasure.label : NoteMeasure.titleLine)
        )
        .padding(.trailing, keptRoom)
      if let second {
        HStack(spacing: 5) {
          if note.kind == .kept, detail == nil {
            Icon(.done, size: 13, weight: 1.6).foregroundStyle(theme.margin.link.color)
          }
          ViewThatFits(in: .horizontal) {
            Text(second).lineLimit(1)
            // When there is no room for both, the words themselves matter more than where they come from. A long value goes
            // on in a second line.
            Text(detail == nil ? note.value ?? second : second).lineLimit(2)
          }
        }
        .font(theme.font(hasValue ? .body : .second).monospacedDigit())
        .foregroundStyle((note.isHeld ? theme.margin.text : soft).color)
        .lineSpacing(0)
        .multilineTextAlignment(.leading)
        .frame(minHeight: theme.line(NoteMeasure.value))
      }
    }
  }

  /// The name ends before *2 kept*.
  private var keptRoom: CGFloat {
    note.others.isEmpty || detail != nil || isOnTheWay && !isActive || isChoosing
      ? 0 : NoteMeasure().kept(note.others.count, scale: theme.textScale)
  }

  /// The ground of the active note is too dark for soft text.
  private var soft: Tint { isActive || isChosen ? theme.margin.text : theme.margin.soft }

  private var second: String? { detail ?? note.secondLine(isActive: isActive) }

  private var label: String { [note.title, second].compactMap { $0 }.joined(separator: ", ") }

  private var state: String {
    let words = Words.current.margin
    return note.isHeld ? words.blackedOut : isActive ? words.beingFilled : words.waiting
  }

  private var buttonLabel: String {
    let words = Words.current.margin
    return switch note.kind {
    case .suggestion(let value), .today(let value): words.useNamed(value, note.title)
    case .savable: words.saveNamed(note.title)
    default: words.putBackNamed(note.title)
    }
  }
}

/// The small cross of a note, and of what lies over the notes. Laid over the right edge of the margin it is always in
/// the same place, in the room that `Measure.noteCrossRoom` leaves.
struct NoteCross: View {
  let name: String
  /// What it is about, for VoiceOver.
  var what: String?
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    Button(action: action) {
      Icon(.close, size: 14)
        .foregroundStyle(theme.margin.soft.color)
        .frame(width: Measure.press, height: Measure.press)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onlyForTab()
    .help(name)
    .accessibilityLabel([name, what].compactMap { $0 }.joined(separator: ", "))
    .padding(.trailing, Measure.noteCross - Measure.press / 2)
  }
}

/// *2 kept*, for the others, such as a second address.
private struct KeptDetails: View {
  /// Of the blank.
  let name: String
  let others: [String]
  let isSoft: Bool
  let onChoose: (String) -> Void
  let onEdit: () -> Void
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let words = Words.current.margin
    Menu {
      ForEach(others, id: \.self) { value in Button(value) { onChoose(value) } }
      Divider()
      Button(words.editDetails, action: onEdit)
    } label: {
      HStack(spacing: 4) {
        Text(words.kept(others.count + 1)).font(theme.font(.second))
        Image(systemName: "chevron.down").font(.system(size: 9 * theme.textScale, weight: .semibold))
      }
      .foregroundStyle((isHovered || !isSoft ? theme.margin.text : theme.margin.soft).color)
      .frame(height: Measure.press)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { isHovered = $0 }
    .help(words.others)
    .accessibilityLabel(words.othersNamed(name))
  }
}

/// The round place in front of a note that chooses it.
private struct ChoiceMark: View {
  let isChosen: Bool
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle().fill((isChosen ? Palette.deep : Palette.paper.opacity(0.5)).color)
        Circle().strokeBorder(theme.margin.box.opacity(isChosen ? 0 : 1).color, lineWidth: 1.3)
        if isChosen { Icon(.done, size: 10, weight: 2.2).foregroundStyle(Palette.cream.color) }
      }
      .frame(width: 14, height: 14)
      .frame(width: Measure.press, height: Measure.press)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onlyForTab()
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// The small arrow that crosses the edge of the paper towards a blank.
struct NoteArrow: View {
  @Themed private var theme

  var body: some View {
    Icon(.intoPage, size: 31, weight: theme.increasesContrast ? 1.35 : 1.05)
      .foregroundStyle(theme.margin.rust.color)
      .allowsHitTesting(false)
  }
}

extension View {
  /// Shows a name again that may be cut short. An empty help would cost each note as much as a real one.
  @ViewBuilder fileprivate func wholeTitle(_ title: String) -> some View {
    if title.count > 24 { help(title) } else { self }
  }
}
