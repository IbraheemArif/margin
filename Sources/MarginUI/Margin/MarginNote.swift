import AppKit
import SwiftUI

/// One line of serif that says how things stand, and one soft line under it.
public struct MarginHead: Equatable, Sendable {
  public var title: String
  public var detail: String
  /// What can be done at once, under the two lines.
  public var offers: [Offer]
  /// What is good to know about them, under them: *Landlord stays empty.*
  public var note: String?
  /// Where a press on the two lines leads.
  public var words: Leading
  /// Nothing is left to do. A tick stands beside the title.
  public var isDone: Bool

  public enum Leading: Sendable {
    /// They say where the person is, and that is found in the contents.
    case toContents
    /// They speak of what waits, and go there.
    case toNext
    /// They only say how things stand.
    case plain
  }

  public struct Offer: Identifiable, Equatable, Sendable {
    public enum ID: Sendable {
      case fillIn, useTheRest, stop, sign, notNeeded, chooseMore, chooseNone
      /// Signs the line in hand, after everything else.
      case signHere
      /// Nothing is left to do here.
      case send
      /// A blank that may need nothing, and saying that it doesn't.
      case goToSpare, leaveSpare
    }
    public var id: ID
    public var title: String
    /// It stands as a quiet line, and not as the wide button: there is something to do before it, as nobody signs a
    /// form that is still empty, or something is being done already, such as going through the blanks.
    public var isQuiet: Bool
    /// What it says where the title has no room.
    public var shorter: Shorter?

    /// Fewer words, and the ones that are missing in the note under them.
    public struct Shorter: Equatable, Sendable {
      public var title: String
      public var note: String

      public init(title: String, note: String) { (self.title, self.note) = (title, note) }
    }

    public init(id: ID, title: String, isQuiet: Bool = false, shorter: Shorter? = nil) {
      self.id = id
      self.title = title
      self.isQuiet = isQuiet
      self.shorter = shorter
    }
  }

  /// What to do next, if any of it is.
  public var next: Offer? { offers.first.flatMap { $0.isQuiet ? nil : $0 } }
  public var others: [Offer] { next == nil ? offers : Array(offers.dropFirst()) }

  public init(
    title: String, detail: String, offers: [Offer] = [], note: String? = nil, words: Leading = .toContents,
    isDone: Bool = false
  ) {
    self.title = title
    self.detail = detail
    self.offers = offers
    self.note = note
    self.words = words
    self.isDone = isDone
  }
}

/// A note beside the thing it is about.
public struct MarginNote: Identifiable, Equatable {
  public enum Kind: Equatable {
    /// Something on the page waits for the person. It has an arrow.
    case waiting
    /// The same, and one of the person's details would fit.
    case suggestion(String)
    /// The blank in hand while going through, with what is to be done there.
    case stop(Stop)
    /// What is typed there could be saved, and offered on other forms.
    case savable
    /// It was, just now.
    case kept
    /// Highlighted words, with what the person wrote beside them, or a remark beside a place on the page.
    case marked(quote: MarginQuote?, remark: String?)
    /// What somebody else wrote. `title` is their name.
    case comment(String)
    /// A remark that is being written. `title` is what it says so far.
    case writing(quote: MarginQuote?)
    /// Words that are selected, and what can be done with them.
    case chosen(canEdit: Bool)
    /// Something that could be done with the page, and the word for it. It can be waved away.
    case offer(String)
    /// The same for a place that asks for a date, with today's in words.
    case today(String)
    /// Something blacked out. Nothing waits, so it has no arrow.
    case heldDetail
  }

  /// The blank in hand while going through.
  public enum Stop: Equatable, Sendable {
    /// One of the person's details stands pale there until it is used.
    case proposal(String)
    /// Nothing is proposed or typed.
    case bare
    /// What is typed, and what was proposed and could take its place.
    case typed(String, instead: String?)
    /// Several boxes of which one is to be ticked.
    case question(isTicked: Bool)
    /// A line to sign. What signs it stands in the head.
    case line

    /// What is or would be written there.
    var value: String? {
      switch self {
      case .proposal(let value), .typed(let value, _): value
      case .bare, .question, .line: nil
      }
    }
  }

  public let id: String
  public var kind: Kind
  public var title: String
  public var detail: String?
  /// The middle of the thing on the page, from the top of the first page, at the current zoom.
  public var anchor: CGFloat
  /// Where that is, in words: *page 2*. It is said when the note is out of view.
  public var place: String?
  /// From the top to the foot of its page, measured as `anchor` is, if it stays in view for as long as that page does. It
  /// is about all of the page then, and not about a place on it.
  public var stays: ClosedRange<CGFloat>?
  /// How far the document is scrolled at least while its page is in view, which is more than nothing if one page is shown at
  /// a time. The head covers the top of that page then, and nobody can scroll to a note under it.
  public var start: CGFloat = 0
  /// Other things that were kept and would fit as well.
  public var others: [String]
  /// How far the middle of the note may be from that place for an arrow to lead there, at the current zoom.
  public var reach: CGFloat = usualReach
  /// Something else lies between that place and the margin, so the arrow would point at that.
  public var isBehind: Bool

  /// Where nobody says how high that place is.
  public static let usualReach: CGFloat = 36

  public init(
    id: String, kind: Kind, title: String, detail: String? = nil, anchor: CGFloat, place: String? = nil,
    stays: ClosedRange<CGFloat>? = nil, others: [String] = [], isBehind: Bool = false
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.anchor = anchor
    self.place = place
    self.stays = stays
    self.others = others
    self.isBehind = isBehind
  }

  var isHeld: Bool { kind == .heldDetail }
  /// The buttons have a line of their own under the words then.
  var isTall: Bool { if case .stop(let stop) = kind { stop != .line } else { false } }

  /// Whether it is the person's own, and waits for nothing.
  var isOwn: Bool {
    switch kind {
    case .marked, .writing, .chosen, .comment, .offer: true
    default: false
    }
  }

  /// The word on its button, if it has one.
  var buttonTitle: String? {
    switch kind {
    case .waiting, .stop, .kept, .marked, .writing, .chosen, .comment, .offer: nil
    case .suggestion: Words.current.margin.use
    case .today: Words.current.margin.today
    case .savable: Words.current.margin.save
    case .heldDetail: Words.current.margin.putBack
    }
  }

  /// What is or would be written there, without a word about where it comes from.
  var value: String? {
    switch kind {
    case .suggestion(let value), .today(let value): value
    case .stop(let stop): stop.value
    default: nil
    }
  }

  /// Whether it is about a blank, and can be chosen together with others.
  var waits: Bool {
    switch kind {
    case .waiting, .suggestion, .stop, .savable, .kept, .today: true
    default: false
    }
  }

  /// The second line. The note being worked on has room to say where its suggestion comes from.
  func secondLine(isActive: Bool) -> String? {
    if case .suggestion(let value) = kind {
      return isActive ? Words.current.margin.fromDetails(value) : value
    }
    if case .stop(let stop) = kind { return stop.value }
    if case .today(let date) = kind { return date }
    if kind == .savable { return Words.current.margin.saveForLater }
    if kind == .kept { return Words.current.margin.savedForLater }
    return detail
  }
}

/// How high a note will be. The layout needs this before the note is on screen, so it is worked out and not measured
/// from the view.
@MainActor
final class NoteMeasure {
  static let gap: CGFloat = 12
  static let titleLine: CGFloat = 19
  /// The name of something with a value under it, and that value.
  static let label: CGFloat = 16
  static let value: CGFloat = 19
  static let smallest: CGFloat = 34
  /// One of many that wait, in a single line.
  static let row: CGFloat = 26
  /// While going through: from the words to the buttons, those, and what is left under them.
  static let overButtons: CGFloat = 10
  static let underButtons: CGFloat = 8
  /// Between the button and the quiet word beside it, which has some room round itself.
  static let besideButton: CGFloat = 10
  static let linkPadding: CGFloat = 7
  static let overStacked: CGFloat = 4

  private struct Key: Hashable {
    var text: String
    var size: CGFloat
    var weight: CGFloat
  }

  private var widths: [Key: CGFloat] = [:]

  /// Everything that decides how high the notes are.
  private struct Saying: Equatable {
    var notes: [MarginNote]
    var active: MarginNote.ID?
    var scale: CGFloat
    var width: CGFloat
  }

  /// And where they go. How far the document is scrolled isn't among it.
  private struct Arrangement: Equatable {
    var saying: Saying
    var levels: [NoteLevel]?
    var highest: CGFloat
    var step: CGFloat
  }

  /// What is the same wherever the notes go.
  private struct Known {
    let saying: Saying
    let ids: [MarginNote.ID]
    let heights: [CGFloat]
    /// How far what is under the words hangs down while they are written.
    let hangs: [Int: CGFloat]
    let active: Int?
    let waiting: MarginNote.ID?
  }

  /// The notes in their places, by their numbers among all notes.
  struct Placed {
    var places: [NoteLayout.Place<Int>] = []
    /// Those that stay in view with their page. They aren't among `places`.
    var staying: [NoteLayout.Staying<Int>] = []
    var ids: [MarginNote.ID] = []
    /// The first one that waits for the person.
    var waiting: MarginNote.ID?
    var active: Int?
    /// The one that somebody is writing.
    var writing: Int?
    /// How many notes come before each of them.
    var turns: [Int] = []
    /// They are the same notes as in the picture before, and only what they are about is seen elsewhere.
    var isGoingAlong = false
  }

  /// The nearest notes out of view as the column was made last, for whoever goes there.
  private(set) var outOfView: (above: MarginNote.ID?, below: MarginNote.ID?)

  func remember(above: MarginNote.ID?, below: MarginNote.ID?) { outOfView = (above, below) }

  private var kept: (for: Arrangement, placed: Placed)?
  private var known: Known?

  /// Where all notes go. That is worked out once and kept while the document is scrolled, because there can be thousands.
  ///
  /// - Parameters:
  ///   - levels: Where what they are about is seen now, while the pages change their size. Without them the notes know it
  ///     themselves.
  ///   - step: See `NoteLayout.places`.
  func placed(
    _ notes: [MarginNote], at levels: [NoteLevel]? = nil, active: MarginNote.ID?, scale: CGFloat, width: CGFloat,
    under highest: CGFloat, step: CGFloat = 1
  ) -> Placed {
    let now = Arrangement(
      saying: Saying(notes: notes, active: active, scale: scale, width: width), levels: levels, highest: highest,
      step: step)
    if let kept, kept.for == now {
      if kept.placed.isGoingAlong { self.kept?.placed.isGoingAlong = false }
      return self.kept?.placed ?? kept.placed
    }
    let known = heights(for: now.saying)
    func level(_ index: Int) -> NoteLevel { levels?[index] ?? notes[index].level }
    let items = notes.indices.map { index in
      let level = level(index)
      return NoteLayout.Item(
        id: index, anchor: level.anchor + (known.hangs[index] ?? 0) / 2, height: known.heights[index],
        start: level.start)
    }
    var places = NoteLayout.places(for: items, active: known.active, top: highest, step: step)
    var turns = kept?.placed.turns ?? []
    if turns.count != places.count { turns = Array(repeating: 0, count: places.count) }
    for (turn, place) in places.enumerated() where turns[place.id] != turn { turns[place.id] = turn }
    // They have a place among the others, so none of these moves when one of them is taken along.
    let staying = places.compactMap { place in level(place.id).stays.map { (place, $0) } }
    if !staying.isEmpty { places.removeAll { level($0.id).stays != nil } }
    let isGoingAlong = kept.map { $0.for.saying == now.saying && $0.for.highest == highest } ?? false
    let placed = Placed(
      places: places, staying: NoteLayout.staying(staying, under: highest), ids: known.ids, waiting: known.waiting,
      active: known.active, writing: known.hangs.keys.first, turns: turns, isGoingAlong: isGoingAlong)
    kept = (now, placed)
    return placed
  }

  /// How high every note is. It stays the same while only the size of the pages is another one.
  private func heights(for saying: Saying) -> Known {
    if let known, known.saying == saying { return known }
    let (notes, scale) = (saying.notes, saying.scale)
    let active = saying.active.flatMap { id in notes.firstIndex { $0.id == id } }
    var hangs: [Int: CGFloat] = [:]
    // What is under the words while they are written hangs down, so that they stay where they are when it goes.
    for (index, note) in notes.enumerated() {
      if case .writing = note.kind { hangs[index] = RemarkRow.underWriting(scale: scale) }
    }
    let known = Known(
      saying: saying, ids: notes.map(\.id),
      heights: notes.enumerated().map { height(of: $1, isActive: $0 == active, scale: scale, width: saying.width) },
      hangs: hangs, active: active, waiting: notes.first(where: \.waits)?.id)
    self.known = known
    return known
  }

  private var lastMade: (ids: [MarginNote.ID], range: Range<Int>)?

  /// Which notes are made while the paper is scrolled or changes its size, by their numbers among `Placed.places`.
  ///
  /// Making one takes a part of the time there is for a picture of the screen, so it is one for each picture before it is
  /// seen. Taking one away takes nearly as long, and as long as taking away many, so they go together.
  ///
  /// - Parameters:
  ///   - near: All that should be made when nothing moves.
  ///   - seen: What has to be there now.
  func made(_ near: Range<Int>, seen: Range<Int>, of placed: Placed) -> Range<Int> {
    var range = near
    // Other notes are all made at once, and so is what is seen after a leap.
    if let last = lastMade, last.ids == placed.ids, last.range.upperBound <= placed.places.count,
      last.range.overlaps(seen)
    {
      range = min(last.range.lowerBound, seen.lowerBound)..<max(last.range.upperBound, seen.upperBound)
      let (over, under) = (range.lowerBound - near.lowerBound, near.upperBound - range.upperBound)
      if under > 0, under >= over {
        range = range.lowerBound..<range.upperBound + 1
      } else if over > 0 {
        range = range.lowerBound - 1..<range.upperBound
      }
      if range.count > near.count + Self.mostLeftBehind { range = range.clamped(to: near) }
    }
    lastMade = (placed.ids, range)
    return range
  }

  /// This many are kept that are out of sight again.
  private static let mostLeftBehind = 24

  private var knownHead: (head: MarginHead, theme: Theme, width: CGFloat, height: CGFloat)?

  /// How high the head is. Several places ask in every picture, and what it says is nearly always the same.
  func height(of head: MarginHead, _ theme: Theme, _ width: CGFloat) -> CGFloat {
    if let knownHead, knownHead.head == head, knownHead.theme == theme, knownHead.width == width {
      return knownHead.height
    }
    let height = HeadView.height(of: head, theme, width)
    knownHead = (head, theme, width, height)
    return height
  }

  /// - Parameters:
  ///   - scale: How much larger than usual the words are.
  ///   - width: Of the margin.
  func height(of note: MarginNote, isActive: Bool, scale: CGFloat, width: CGFloat) -> CGFloat {
    switch note.kind {
    case .chosen, .offer: return (30 * scale).rounded()
    case .comment(let text):
      return RemarkRow.height(quote: nil, comment: text, scale: scale, width: width) + (18 * scale).rounded()
    case .marked(let quote, let remark):
      return RemarkRow.height(quote: quote, remark: remark, scale: scale, width: width)
    case .writing(let quote):
      return RemarkRow.height(
        quote: quote, remark: note.title.isEmpty ? " " : note.title, scale: scale, width: width)
        + RemarkRow.underWriting(scale: scale)
    case .stop(let stop) where isActive && stop != .line:
      // The name, what stands in the blank, and the buttons. The line for that is there before anything is typed, so that
      // nothing jumps with the first letter.
      let lines = CGFloat(titleLines(of: note, scale: scale, width: width))
      let values: CGFloat =
        if case .question = stop { 0 } else { CGFloat(valueLines(of: note, isActive: true, scale, width)) }
      return lines * (Self.label * scale).rounded() + values * (Self.value * scale).rounded() + Self.overButtons
        + buttons(for: stop, scale: scale, width: width).height + Self.underButtons
    default: break
    }
    let lines = isActive || !note.waits ? titleLines(of: note, scale: scale, width: width) : 1
    let hasSecond = note.secondLine(isActive: isActive) != nil
    var height = CGFloat(lines) * ((hasSecond ? Self.label : Self.titleLine) * scale).rounded()
    if hasSecond {
      height += CGFloat(valueLines(of: note, isActive: isActive, scale, width)) * (Self.value * scale).rounded()
    }
    return max(height, ((note.waits && !isActive ? Self.row : Self.smallest) * scale).rounded())
  }

  /// What is held back has no cross, and its words need the room.
  static func trailing(of note: MarginNote) -> CGFloat {
    note.isHeld ? Measure.noteTrailing : Measure.noteCrossRoom
  }

  /// The words of a note have this much of the margin.
  private func room(of note: MarginNote, scale: CGFloat, width margin: CGFloat) -> CGFloat {
    let room = margin - Measure.noteLeading - Self.trailing(of: note)
    // While going through, the buttons have a line of their own.
    guard !note.isTall, let button = note.buttonTitle else { return room }
    return room - width(of: button, type: .button, scale: scale) - 2 * MarginButton.Size.small.padding - Self.gap
  }

  /// Names come from the page and can be long. Two lines are enough to know one by, and the tooltip has the rest.
  func titleLines(of note: MarginNote, scale: CGFloat, width margin: CGFloat) -> Int {
    var room = room(of: note, scale: scale, width: margin)
    if !note.others.isEmpty { room -= kept(note.others.count, scale: scale) }
    let isSmall = note.waits || note.secondLine(isActive: false) != nil
    return width(of: note.title, type: isSmall ? .second : .name, scale: scale) > room ? 2 : 1
  }

  /// A value is never made smaller. A long one has a second line.
  func valueLines(of note: MarginNote, isActive: Bool, _ scale: CGFloat, _ margin: CGFloat) -> Int {
    guard let value = note.value ?? note.secondLine(isActive: isActive) else { return 1 }
    if value.contains(where: \.isNewline) { return 2 }
    return width(of: value, type: .body, scale: scale) > room(of: note, scale: scale, width: margin) ? 2 : 1
  }

  /// How much room the buttons have to have. What was proposed and can take the place of what is typed stands beside
  /// *Next*, in two lines if it is long, and under it if that isn't enough.
  func buttons(for stop: MarginNote.Stop, scale: CGFloat, width margin: CGFloat) -> (height: CGFloat, isStacked: Bool) {
    let height = (MarginButton.Size.regular.height + 16 * (scale - 1)).rounded()
    guard case .typed(_, let instead?) = stop else { return (height, false) }
    let words = Words.current.margin
    let long = width(of: words.useInstead(instead), type: .button, scale: scale)
    let line = (Self.label * scale).rounded()
    let all = margin - Measure.noteLeading - Measure.noteCrossRoom
    let next = width(of: words.goOn, type: .button, scale: scale) + 2 * MarginButton.Size.regular.padding
    let beside = all - next - Self.besideButton - 2 * Self.linkPadding
    if long <= beside { return (height, false) }
    // Lines break between words, so a second one is never quite full.
    if long <= beside * 1.7 { return (max(height, 2 * line), false) }
    let small = (MarginButton.Size.small.height + 16 * (scale - 1)).rounded()
    return (height + Self.overStacked + (long <= all ? small : max(small, 2 * line)), true)
  }

  /// How wide *2 kept* is, with its small arrow and what keeps it from the name.
  func kept(_ others: Int, scale: CGFloat) -> CGFloat {
    width(of: Words.current.margin.kept(others + 1), type: .second, scale: scale) + 24
  }

  private func width(of text: String, type: ControlType, scale: CGFloat) -> CGFloat {
    let key = Key(text: text, size: type.size * scale, weight: type.weight)
    if let known = widths[key] { return known }
    let font = SystemFont.nsFont(size: key.size, weight: key.weight)
    let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
    widths[key] = width
    return width
  }
}
