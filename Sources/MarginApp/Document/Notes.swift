import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import SwiftUI

/// What a note in the margin is about.
public enum NoteTarget: Hashable, Sendable {
  case blank(BlankPlace)
  /// Something blacked out.
  case held(Mark.ID)
  /// A highlight or a remark.
  case mark(Mark.ID)
  case chosenWords
  /// One by somebody else: its page, its number there, and where it is.
  case comment(Page.ID, Int, CGRect)
  /// A page that is crooked.
  case crooked(Page.ID)

  var id: String {
    switch self {
    case .blank(let place): "\(place.page) \(place.blank)"
    case .held(let id): id.uuidString
    case .mark(let id): "mark " + id.uuidString
    case .chosenWords: "chosen"
    case .comment(let page, let number, _): "comment \(page) \(number)"
    case .crooked(let page): "crooked \(page)"
    }
  }
}

/// One note before it has a place in the margin.
struct NoteFact: Equatable {
  var target: NoteTarget
  var title: String
  var detail: String?
  var suggestion: String?
  /// Other things that could be put there.
  var others: [String] = []
  /// What is typed there could be saved for other forms.
  var isSavable = false
  /// What is suggested is today's date.
  var isToday = false
  /// While going through, what the one in hand has to do.
  var stop: MarginNote.Stop?
  /// What is typed there was just kept for other forms.
  var isKept = false
  /// Another blank lies between it and the edge of the paper, so an arrow would point at that one.
  var isBehind = false
  /// What it stands beside.
  struct Beside: Equatable {
    let area: CGRect
    let page: Page.ID

    static func area(_ area: CGRect, page: Page.ID) -> Beside { Beside(area: area, page: page) }
  }
  var beside: Beside
  var isCounted = true
  /// How it looks if it is the person's own.
  var own: MarginNote.Kind?
}

extension DocumentModel {
  /// Everything that waits for the person, everything that is blacked out, and what was written beside the pages.
  var notes: [PageNotes] {
    let known = known.notes { packet.index(of: $0) }
    return waitingNotes + known.held + ownNotes(known.own) + known.comments + known.crooked + differenceNotes
  }
  var noteFacts: [NoteFact] { notes.flatMap(\.facts) }

  /// How many things still need the person. The blank in hand has its note also when it is filled in.
  public var waitingCount: Int {
    let all = known.totals.unfilledNotes - currentSigners.notWaitingCount
    guard let page = activeBlank?.page, let facts = known[page] else { return all }
    return all - waitingNotes(on: page, facts) + waitingFacts(on: page, facts, [:]).count(where: \.isCounted)
  }
  /// The same for a copy of some pages. What is filled in isn't left there, whatever is in hand.
  func waitingCount(on pages: Set<Page.ID>) -> Int {
    blankPages.reduce(0) { count, page in
      count + (pages.contains(page) ? known[page].map { waitingNotes(on: page, $0) } ?? 0 : 0)
    }
  }
  /// The questions among them: several boxes of which one is to be ticked.
  func unansweredCount(on pages: Set<Page.ID>) -> Int {
    blankPages.filter(pages.contains).compactMap { known[$0] }.reduce(0) { count, facts in
      count + Set(facts.blanks.filter { facts.unfilled.contains($0.id) }.compactMap(\.choice?.id)).count
    }
  }
  public var heldDetailCount: Int { known.totals.blackouts }
  /// Whether something is covered that the app found, and not only what somebody saw.
  var hasFoundDetails: Bool { known.signs.hasFound }
  public var heldPageCount: Int { packet.heldPageCount }

  /// - Parameter proposed: What is proposed for the blanks of the page that wait. A value is proposed once, so that
  ///   depends on all the others.
  func waitingFacts(on page: Page.ID, _ facts: PageFacts, _ proposed: [FormBlank.ID: String]) -> [NoteFact] {
    let waiting = waiting(on: page, facts)
    var asked: Set<String> = []
    return facts.blanks.compactMap { blank in
      let place = BlankPlace(page: page, blank: blank.id)
      let isActive = activeBlank == place
      guard let choice = blank.choice else {
        guard isActive || waiting.contains(blank.id) else { return nil }
        // While something is typed, what goes on with it is offered.
        let stop = isActive && goingThrough != nil ? stopInHand(blank, at: place) : nil
        let suggestion =
          stop != nil
          ? proposalInHand?.value
          : facts.empty.contains(blank.id) ? proposed[blank.id] : suggestion(for: blank, at: place)
        let others = suggestion == nil ? [] : suggestions(for: blank, at: place).filter { $0 != suggestion }
        return NoteFact(
          target: .blank(place), title: blank.name, suggestion: suggestion, others: others,
          isSavable: isActive && savable(for: blank, at: place) != nil, isToday: blank.date != nil, stop: stop,
          isKept: isActive && justKept == place && savable(for: blank, at: place) == nil,
          isBehind: isBehind(blank, among: facts.blanks),
          beside: .area(blank.area, page: page), isCounted: !blank.isOptional)
      }
      // One question, however many boxes it has.
      guard asked.insert(choice.id).inserted else { return nil }
      let active = facts.blanks.first {
        $0.choice?.id == choice.id && activeBlank == BlankPlace(page: page, blank: $0.id)
      }
      guard active != nil || waiting.contains(blank.id) else { return nil }
      return NoteFact(
        target: .blank(BlankPlace(page: page, blank: (active ?? blank).id)),
        title: choice.name,
        stop: active != nil && goingThrough != nil ? .question(isTicked: isAnswered(choice, on: page)) : nil,
        isBehind: isBehind(active ?? blank, among: facts.blanks),
        beside: .area((active ?? blank).area, page: page),
        isCounted: !blank.isOptional)
    }
  }

  /// What the note in hand says and offers while going through.
  private func stopInHand(_ blank: FormBlank, at place: BlankPlace) -> MarginNote.Stop {
    if blank.kind == .signature { return .line }
    if blank.kind == .tick { return .bare }
    if let proposed = proposalInHand { return .proposal(proposed.value) }
    guard let typed = answer(in: place)?.answer?.value, !typed.isEmpty else { return .bare }
    return .typed(typed, instead: insteadInHand?.value)
  }

  /// Whether another blank or box lies between one and the edge of the paper that the margin begins at. The boxes of its
  /// own question don't count.
  private func isBehind(_ blank: FormBlank, among all: [FormBlank]) -> Bool {
    all.contains { other in
      other.id != blank.id && (blank.choice == nil || other.choice != blank.choice)
        && other.area.minX >= blank.area.maxX - 1 && other.area.minY < blank.area.midY
        && other.area.maxY > blank.area.midY
    }
  }

  // MARK: How blanks are lit

  /// How strongly a blank is lit on the page, and whether a line under it says what an arrow can't.
  enum Wash: Equatable { case none, half, full }

  /// - Parameter isPointed: The pointer is on its note.
  func wash(of blank: FormBlank, at place: BlankPlace, isPointed: Bool) -> Wash {
    if isPointed { return .full }
    let isEmpty = isEmpty(blank, at: place)
    if takesCarried(blank) { return isEmpty && !blank.isOptional ? .full : .none }
    if tool == .fill, blank.isSpare, isEmpty { return .half }
    guard isEmpty, !blank.isOptional, blank.kind == .signature ? tool == .sign : tool == .fill,
      blank.choice.map({ !isAnswered($0, on: place.page) }) ?? !isSomebodyElses(blank, at: place)
    else { return .none }
    return .full
  }

  /// The blank that the margin speaks of now, if it lies behind another one. Its note has no arrow then, and a line under
  /// it says which one is meant.
  var blankWithLine: BlankPlace? {
    guard let place = activeBlank ?? (tool == .fill ? firstWaiting : nil), let facts = known[place.page],
      let blank = facts.blanks.first(where: { $0.id == place.blank }), isBehind(blank, among: facts.blanks)
    else { return nil }
    return place
  }

  /// The first one that has a note.
  private var firstWaiting: BlankPlace? {
    guard known.signs.isUnfilled else { return nil }
    for page in blankPages {
      guard let facts = known[page], !facts.unfilled.isEmpty, case let waiting = waiting(on: page, facts),
        let first = facts.blanks.first(where: { waiting.contains($0.id) })
      else { continue }
      return BlankPlace(page: page, blank: first.id)
    }
    return nil
  }

  // MARK: What the notes do

  /// Goes to what a note is about.
  public func go(to target: NoteTarget) {
    findStart = nil
    switch target {
    case .blank(let place): goToBlank(place)
    case .mark(let id):
      desk?.takeKeyboard()
      guard let page = packet.page(with: id), let mark = page[id] else { return }
      if !mark.isPlace { select(id) }
      desk?.reveal(page.id, mark.frame, isGentle: true)
      desk?.bringOut(target, beside: mark.frame, on: page.id)
    case .chosenWords: break
    case .crooked(let id):
      if let page = page(id) { desk?.revealWithNote(id, Self.top(of: page), target) }
    case .comment(let page, _, let area):
      desk?.reveal(page, area, isGentle: true)
      desk?.bringOut(target, beside: area, on: page)
    case .held(let id):
      desk?.takeKeyboard()
      guard let page = packet.page(with: id), let mark = page[id] else { return }
      // These tools begin something anywhere, also right beside the area, where its dots would be.
      select(tool == .draw || tool == .blackOut ? nil : id)
      desk?.reveal(page.id, mark.frame, isGentle: true)
      desk?.bringOut(target, beside: mark.frame, on: page.id)
    }
  }

  /// The black area that the pointer is on the note of.
  var pointedArea: (page: Page, mark: Mark)? {
    guard case .held(let id) = pointedNote, let page = packet.page(with: id), let mark = page[id]
    else { return nil }
    return (page, mark)
  }
}
