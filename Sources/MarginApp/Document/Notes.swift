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
  /// A page that lies crooked.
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
  enum Beside: Equatable {
    case area(CGRect, page: Page.ID)
  }
  var beside: Beside
  var isCounted = true
  /// How it looks if it is the person's own.
  var own: MarginNote.Kind?
}

extension DocumentModel {
  /// Everything that waits for the person, and everything that is blacked out.
  var noteFacts: [NoteFact] {
    waitingFacts + heldFacts + ownFacts + commentFacts + crookedFacts + differenceFacts
  }

  /// How many things still need the person.
  public var waitingCount: Int { waitingFacts.count(where: \.isCounted) }
  /// The same for a copy of some pages. The blank in hand has its note also when it is filled in, and
  /// isn't left then.
  func waitingCount(on pages: Set<Page.ID>) -> Int {
    waitingFacts.count { fact in
      guard fact.isCounted, case .blank(let place) = fact.target, pages.contains(place.page),
        let blank = blank(at: place)
      else { return false }
      return waits(blank, at: place)
    }
  }
  public var heldDetailCount: Int { packet.pages.reduce(0) { $0 + $1.blackoutCount } }
  /// Whether something is covered that the app found, and not only what somebody saw.
  var hasFoundDetails: Bool { packet.pages.contains { $0.marks.contains { $0.blackout?.kind != nil } } }
  public var heldPageCount: Int { packet.heldBack.count - heldDetailCount }

  private var waitingFacts: [NoteFact] {
    // A value is proposed once, so what an empty blank is offered depends on all the others.
    let proposed = Dictionary(
      proposals(skipping: goingThrough?.decided ?? []).map { ($0.place, $0.value) }, uniquingKeysWith: { a, _ in a })
    let inHand = proposalInHand
    return packet.pages.flatMap { page -> [NoteFact] in
      let all = blanks(on: page)
      var asked: Set<String> = []
      return all.compactMap { blank in
        let place = BlankPlace(page: page.id, blank: blank.id)
        guard let choice = blank.choice else {
          let isActive = activeBlank == place
          let isEmpty = isEmpty(blank, at: place)
          guard isActive || (isEmpty && !blank.isOptional && !isSomebodyElses(blank, at: place)) else { return nil }
          // While something is typed, what goes on with it is offered.
          let suggestion =
            inHand?.place == place ? inHand?.value : isEmpty ? proposed[place] : suggestion(for: blank, at: place)
          let others = suggestion == nil ? [] : suggestions(for: blank, at: place).filter { $0 != suggestion }
          return NoteFact(
            target: .blank(place), title: blank.name, suggestion: suggestion, others: others,
            isSavable: savable(for: blank, at: place) != nil, isToday: blank.date != nil,
            progress: inHand?.place == place
              ? goingThrough.map { MarginNote.Progress(place: $0.position, count: $0.count) } : nil,
            beside: .area(blank.area, page: page.id), isCounted: !blank.isOptional)
        }
        // One question, however many boxes it has.
        guard asked.insert(choice.id).inserted else { return nil }
        let active = all.first {
          $0.choice?.id == choice.id && activeBlank == BlankPlace(page: page.id, blank: $0.id)
        }
        guard active != nil || (!blank.isOptional && !isAnswered(choice, on: page.id)) else {
          return nil
        }
        return NoteFact(
          target: .blank(BlankPlace(page: page.id, blank: (active ?? blank).id)),
          title: choice.name, beside: .area((active ?? blank).area, page: page.id),
          isCounted: !blank.isOptional)
      }
    }
  }

  private var heldFacts: [NoteFact] {
    packet.heldBack.compactMap { item in
      guard case .area(let blackout, let page) = item.kind else { return nil }
      return NoteFact(
        target: .held(item.id),
        title: name(of: blackout, on: page) ?? "Part of the page",
        detail: text(under: blackout, on: page), beside: .area(blackout.area, page: page))
    }
  }

  /// What some words under a black area are. It is worked out once for each, because that takes a
  /// third of a millisecond, and the margin is asked again with every change.
  func heldName(of text: String) -> String {
    if let name = heldNames[text] { return name }
    let name = engines.pages.name(for: text)
    heldNames[text] = name
    return name
  }

  /// Whether these pages were all read, and there are blanks on them. Otherwise nothing can be said
  /// about what is left to fill in. Nobody looks for them on pages that are left out.
  func knowsBlanks(on pages: Set<Page.ID>) -> Bool {
    pages.contains { blanks(on: $0).contains { !$0.isOptional } }
      && pages.allSatisfy { blanks[$0] != nil && page($0) != nil }
  }

  /// The line of serif over the margin, and the soft one under it.
  public var head: MarginHead {
    if let headOfChoosing { return headOfChoosing }
    let words = Words.current.margin
    let count = waitingCount
    // The message about what was found is soon gone, and nobody may take that for all there is.
    let held =
      hasFoundDetails
      ? words.heldAndFound(heldDetailCount, heldPageCount) : words.held(heldDetailCount, heldPageCount)
    // Only a form that is filled in is ready. Of a letter nobody knows that, nor of what wasn't read.
    guard count > 0 || knowsBlanks(on: Set(packet.pages.map(\.id))) else {
      let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
      return MarginHead(
        title: words.position(page + 1, packet.pages.count), detail: aboutNoBlanks ?? held ?? chapterInView ?? "")
    }
    let offers = headOffers
    let note = goingThrough == nil ? noteOnSigners(words) : nil
    return MarginHead(
      title: words.leftToFill(count),
      // What was found has to be read again, whatever else there is to do. Otherwise the reason fits what stands under it.
      detail: (hasFoundDetails ? held : nil) ?? whyNext(offers.first?.id, count) ?? held
        ?? (count == 0 ? note ?? words.ready : count > 1 ? words.nextHint : words.oneHint), offers: offers,
      note: offers.contains { $0.id == .sign } ? note : nil)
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
    case .chosenWords, .crooked: break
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

  /// What a page that is held back is called. It has no number now, and the one it had is under another page.
  func title(ofHeld page: Page.ID) -> String {
    pageTitles[page].flatMap { $0.isEmpty ? nil : $0 } ?? Words.current.margin.heldPage
  }

  /// Reads what stands first on a page that is held back, so that one can say which one it is.
  func readTitles() {
    for item in packet.heldBack {
      guard case .page(let page, _) = item.kind, pageTitles[page.id] == nil else { continue }
      pageTitles[page.id] = ""
      Task { [engines, weak self] in
        let words = (try? await engines.pages.words(on: page)) ?? []
        let line = words.filter { $0.line == words.first?.line }.map(\.text)
        self?.pageTitles[page.id] = line.joined(separator: " ")
      }
    }
  }
}
