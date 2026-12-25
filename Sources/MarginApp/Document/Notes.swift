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
  /// While going through, the one in hand says how far it has come.
  var progress: MarginNote.Progress?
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
    let inHand = activeBlank?.page == page ? proposalInHand : nil
    let waiting = waiting(on: page, facts)
    var asked: Set<String> = []
    return facts.blanks.compactMap { blank in
      let place = BlankPlace(page: page, blank: blank.id)
      let isActive = activeBlank == place
      guard let choice = blank.choice else {
        guard isActive || waiting.contains(blank.id) else { return nil }
        // While something is typed, what goes on with it is offered.
        let suggestion =
          inHand?.place == place
          ? inHand?.value : facts.empty.contains(blank.id) ? proposed[blank.id] : suggestion(for: blank, at: place)
        let others = suggestion == nil ? [] : suggestions(for: blank, at: place).filter { $0 != suggestion }
        return NoteFact(
          target: .blank(place), title: blank.name, suggestion: suggestion, others: others,
          isSavable: isActive && savable(for: blank, at: place) != nil, isToday: blank.date != nil,
          progress: inHand?.place == place
            ? goingThrough.map { MarginNote.Progress(place: $0.position, count: $0.count) } : nil,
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
        title: choice.name, beside: .area((active ?? blank).area, page: page),
        isCounted: !blank.isOptional)
    }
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
    case .chosenWords: break
    case .crooked(let id):
      if let page = page(id) { desk?.revealWithNote(id, Self.top(of: page), target) }
    case .comment(let page, _, let area): desk?.reveal(page, area, isGentle: true)
    case .held(let id):
      desk?.takeKeyboard()
      guard let page = packet.page(with: id), let mark = page[id] else { return }
      // These tools begin something anywhere, also right beside the area, where its dots would be.
      select(tool == .draw || tool == .blackOut ? nil : id)
      desk?.reveal(page.id, mark.frame, isGentle: true)
    }
  }

  /// The black area that the pointer is on the note of.
  var pointedArea: (page: Page, mark: Mark)? {
    guard case .held(let id) = pointedNote, let page = packet.page(with: id), let mark = page[id]
    else { return nil }
    return (page, mark)
  }
}
