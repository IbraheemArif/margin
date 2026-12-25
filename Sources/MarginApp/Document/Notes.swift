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

  func heldFacts(on page: Page) -> [NoteFact] {
    (wordsAside?.covered(on: page) ?? page.covered).map { mark, blackout, words in
      NoteFact(
        target: .held(mark), title: name(of: blackout, over: words, on: page) ?? "Part of the page",
        detail: Self.shown(words), beside: .area(blackout.area, page: page.id))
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
    pages.contains { known[$0]?.asks == true } && pages.allSatisfy { known[$0]?.isRead == true }
  }
  /// The same for all pages.
  private var knowsAllBlanks: Bool { known.totals.asking > 0 && known.totals.read == known.totals.pages }

  /// The line of serif over the margin, and the soft one under it.
  public var head: MarginHead {
    if let headOfChoosing { return headOfChoosing }
    let words = Words.current.margin
    let count = waitingCount
    // The message about what was found is soon gone, and nobody may take that for all there is.
    let notLooked = hasFoundDetails ? Words.current.hiding.notLooked(pagesNotLookedThrough) : nil
    let held =
      hasFoundDetails
      ? notLooked ?? words.heldAndFound(heldDetailCount, heldPageCount) : words.held(heldDetailCount, heldPageCount)
    // Only a form that is filled in is ready. Of a letter nobody knows that, nor of what wasn't read.
    guard count > 0 || knowsAllBlanks else {
      let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
      if hasFoundDetails {
        let words = Words.current.hiding
        // Once anything was put back, or something else is black too, nobody knows any more how many details that is.
        let isSo = blackedOut.map { $0.areas == heldDetailCount && $0.found == known.totals.found } == true
        return MarginHead(
          title: words.again,
          detail: notLooked ?? blackedOut.flatMap { isSo ? words.doneMeans($0.details, $0.places) : nil }
            ?? words.areBlack(heldDetailCount))
      }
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

  /// What a page that is held back is called. It has no number now, and the one it had is under another page.
  func title(ofHeld page: Page.ID) -> String {
    pageTitles[page].flatMap { $0.isEmpty ? nil : $0 } ?? Words.current.margin.heldPage
  }

  /// Reads what stands first on a page that is held back, so that one can say which one it is.
  func readTitles() {
    for page in packet.heldPages where pageTitles[page.id] == nil {
      pageTitles[page.id] = ""
      Task { [engines, weak self] in
        let words = (try? await engines.pages.bareWords(on: page)) ?? []
        let line = words.filter { $0.line == words.first?.line }.map(\.text)
        self?.pageTitles[page.id] = line.joined(separator: " ")
      }
    }
  }
}
