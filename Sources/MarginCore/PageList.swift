import Foundation

/// Which pages are different since somebody asked last. Whoever shows something of each page looks only at those again.
public struct PageChanges: Equatable, Sendable {
  /// Those that look different or have something else on them, with another number under them or another watermark, and
  /// those that have come or gone.
  public internal(set) var pages: Set<Page.ID> = []
  /// Pages came, went, were left out or put back, or lie in another order.
  public internal(set) var isOtherOrder = false

  public var isEmpty: Bool { pages.isEmpty && !isOtherOrder }

  public init(pages: Set<Page.ID> = [], isOtherOrder: Bool = false) {
    (self.pages, self.isOtherOrder) = (pages, isOtherOrder)
  }

  /// Both of them, as if they had been one.
  public func and(_ others: PageChanges) -> PageChanges {
    PageChanges(pages: pages.union(others.pages), isOtherOrder: isOtherOrder || others.isOtherOrder)
  }
}

/// The pages of a packet in their order, with what is asked of all of them together all the time: which ones are sent,
/// where each one is, and on which page a mark lies.
///
/// It is the only place that holds the pages, and nothing else changes them. Every change ends with `settle`, which
/// brings what is known up to date for the pages that were touched. So neither moving a mark nor asking for a page goes
/// through all of them, however many there are.
struct PageList: Sendable {
  /// All of them, also those that were left out or deleted.
  private(set) var every: [Page]
  /// Those that are sent, with their numbers and their watermark.
  private(set) var sent: [Page] = []
  /// How many there are without those that were deleted, and how many of them are left out.
  private(set) var count = 0
  private(set) var heldCount = 0
  /// What is different since somebody asked last.
  private(set) var changes = PageChanges()
  /// How many pages were looked at until now. The tests count them.
  private(set) var looks = 0

  /// Where each page is in `every`, and in `sent`.
  private var places: [Page.ID: Int] = [:]
  private var sentPlaces: [Page.ID: Int] = [:]
  /// The page that each mark is on, also if nobody can see it there.
  private var homes: [Mark.ID: Page.ID] = [:]
  /// The pages with black that says nothing yet, also if they are left out.
  private var blind: Set<Page.ID> = []
  /// The numbers and watermarks that were worked out before.
  private var made: [Page.ID: PageLabels.Made] = [:]

  /// What `settle` has to do.
  private var touched: Set<Page.ID> = []
  private var isRearranged = false
  private var isResized = false

  init(_ every: [Page], labels: PageLabels) {
    self.every = every
    for page in every { for mark in page.everyMark { homes[mark.id] = page.id } }
    blind = Set(every.filter(\.waitsForWords).map(\.id))
    rearrange()
    settle(labels)
    changes = PageChanges()
  }

  // MARK: Finding

  /// A page, whatever became of it.
  subscript(id: Page.ID) -> Page? { places[id].map { every[$0] } }

  /// The place of a page among all of them, and among those that are sent.
  func place(of id: Page.ID) -> Int? { places[id] }
  func index(of id: Page.ID) -> Int? { sentPlaces[id] }

  /// The page a mark is on, whatever became of that page.
  func home(of mark: Mark.ID) -> Page.ID? { homes[mark] }

  mutating func takeChanges() -> PageChanges {
    defer { changes = PageChanges() }
    return changes
  }

  // MARK: Changing

  /// What becomes of a mark. Nil means that it goes, and `index` is where it comes among all marks of the page if it
  /// wasn't there.
  struct Turn {
    let id: Mark.ID
    var mark: Mark?
    var index: Int
  }

  /// Changes the marks of a page one after another, and returns what takes each of that back. Nil if there is no such
  /// page.
  mutating func change(_ turns: [Turn], on page: Page.ID) -> [Turn]? {
    guard let place = places[page] else { return nil }
    var marks = every[place].everyMark
    let before = Self.takeOut(turns, of: &marks) ?? Self.put(turns, among: &marks, known: homes)
    let back =
      before
      ?? turns.map { turn in
        // One that is nowhere needn't be looked for.
        let existing = homes[turn.id] == nil ? nil : marks.firstIndex { $0.id == turn.id }
        let back = Turn(id: turn.id, mark: existing.map { marks[$0] }, index: existing ?? turn.index)
        switch (existing, turn.mark) {
        case (let existing?, let mark?): marks[existing] = mark
        case (let existing?, nil): marks.remove(at: existing)
        case (nil, let mark?): marks.insert(mark, at: min(turn.index, marks.count))
        case (nil, nil): break
        }
        follow(turn, on: page)
        return back
      }
    if before != nil { for turn in turns { follow(turn, on: page) } }
    every[place].everyMark = marks
    touched.insert(page)
    return back
  }

  private mutating func follow(_ turn: Turn, on page: Page.ID) {
    if turn.mark != nil { homes[turn.id] = page } else if homes[turn.id] == page { homes[turn.id] = nil }
  }

  /// Many that go at once, in the order they lie in. One by one, each would move all that lie over it.
  private static func takeOut(_ turns: [Turn], of marks: inout [Mark]) -> [Turn]? {
    guard turns.count > 8, turns.allSatisfy({ $0.mark == nil }) else { return nil }
    var next = turns[...]
    var (left, back): ([Mark], [Turn]) = ([], [])
    for mark in marks {
      if mark.id == next.first?.id {
        next.removeFirst()
        back.append(Turn(id: mark.id, mark: mark, index: left.count))
      } else {
        left.append(mark)
      }
    }
    guard next.isEmpty else { return nil }
    marks = left
    return back
  }

  /// The way back from that: many that come at once, the last one first.
  private static func put(_ turns: [Turn], among marks: inout [Mark], known homes: [Mark.ID: Page.ID]) -> [Turn]? {
    guard turns.count > 8, turns.allSatisfy({ $0.mark != nil && homes[$0.id] == nil && $0.index <= marks.count }),
      zip(turns, turns.dropFirst()).allSatisfy({ $0.index >= $1.index }),
      Set(turns.map(\.id)).count == turns.count
    else { return nil }
    var all: [Mark] = []
    all.reserveCapacity(marks.count + turns.count)
    var from = 0
    for turn in turns.reversed() {
      all += marks[from..<turn.index]
      from = turn.index
      if let mark = turn.mark { all.append(mark) }
    }
    marks = all + marks[from...]
    return turns.map { Turn(id: $0.id, mark: nil, index: $0.index) }
  }

  /// The pages with black that says nothing yet, in their order.
  var pagesWithBlind: [Page] { blind.compactMap { places[$0] }.sorted().map { every[$0] } }

  /// Writes down what is under some marks. `settle` comes after it, as after every change.
  mutating func learn(_ texts: [Mark.ID: String], _ learn: (Mark, String) -> Mark) {
    for id in Set(texts.keys.compactMap { homes[$0] }) {
      guard let place = places[id] else { continue }
      let before = every[place].everyMark
      let after = before.map { mark in texts[mark.id].map { learn(mark, $0) } ?? mark }
      guard after != before else { continue }
      every[place].everyMark = after
      touched.insert(id)
    }
  }

  /// Another sheet of paper under a page, with every mark that is on it from now on. Returns the page as it was.
  mutating func change(_ id: Page.ID, to sheet: Sheet, original: Sheet?, marks: [Mark]) -> Page? {
    guard let place = places[id] else { return nil }
    let before = every[place]
    for mark in before.everyMark where homes[mark.id] == id { homes[mark.id] = nil }
    for mark in marks { homes[mark.id] = id }
    var page = before
    (page.sheet, page.original) = (sheet, original)
    page.everyMark = marks
    every[place] = page
    touched.insert(id)
    if page.size != before.size { isResized = true }
    return before
  }

  /// Leaves pages out or deletes them, or takes that back.
  mutating func change(_ ids: [Page.ID], _ change: (inout Page) -> Void) {
    for place in ids.compactMap({ places[$0] }) { change(&every[place]) }
    touched.formUnion(ids)
    isRearranged = true
  }

  /// Puts all pages in another order. Returns false if these aren't all of them.
  mutating func arrange(_ ids: [Page.ID]) -> Bool {
    let ordered = ids.compactMap { self[$0] }
    guard ordered.count == every.count else { return false }
    every = ordered
    rearrange()
    return true
  }

  /// Each of them comes to its place among those that are there by then.
  mutating func insert(_ new: [History.Placed]) {
    var left = every[...]
    var all: [Page] = []
    all.reserveCapacity(every.count + new.count)
    for item in new {
      if item.index < all.count {
        all.insert(item.page, at: max(item.index, 0))
      } else {
        let between = left.prefix(item.index - all.count)
        all += between
        left = left.dropFirst(between.count)
        all.append(item.page)
      }
      for mark in item.page.everyMark { homes[mark.id] = item.page.id }
      touched.insert(item.page.id)
    }
    every = all + left
    rearrange()
  }

  /// Takes pages out as if they had never been there, and returns them with their places.
  mutating func remove(_ ids: [Page.ID]) -> [History.Placed] {
    let ids = Set(ids)
    let gone = every.enumerated().filter { ids.contains($0.element.id) }
      .map { History.Placed(page: $0.element, index: $0.offset) }
    for page in gone.map(\.page) { for mark in page.everyMark where homes[mark.id] == page.id { homes[mark.id] = nil } }
    every.removeAll { ids.contains($0.id) }
    touched.formUnion(ids)
    rearrange()
    return gone
  }

  /// The next edit of the same change may look for its pages already.
  private mutating func rearrange() {
    places = Dictionary(uniqueKeysWithValues: every.enumerated().map { ($1.id, $0) })
    isRearranged = true
  }

  // MARK: What follows from the pages

  /// Brings up to date what follows from the pages that were touched. Only when pages have come, gone or changed places
  /// does it look at all of them.
  mutating func settle(_ labels: PageLabels) {
    if isRearranged || isResized && !labels.isEmpty {
      gather(labels)
    } else {
      looks += touched.count
      for id in touched {
        guard let place = places[id], let index = sentPlaces[id] else { continue }
        var page = every[place]
        (page.number, page.watermark) = (sent[index].number, sent[index].watermark)
        sent[index] = page
      }
    }
    for id in touched {
      if self[id]?.waitsForWords == true { blind.insert(id) } else { blind.remove(id) }
    }
    changes.pages.formUnion(touched)
    if isRearranged { changes.isOtherOrder = true }
    (touched, isRearranged, isResized) = ([], false, false)
  }

  /// Lists the pages that are sent, and gives each its number and its watermark.
  mutating func gather(_ labels: PageLabels) {
    looks += every.count
    let (before, beforePlaces) = (sent, sentPlaces)
    sent = every.filter(\.isSent)
    count = every.count { !$0.isGone }
    heldCount = count - sent.count
    if isRearranged { sentPlaces = Dictionary(uniqueKeysWithValues: sent.enumerated().map { ($1.id, $0) }) }
    var labelled: [Page.ID: PageLabels.OnPage] = [:]
    if labels.isEmpty {
      made = [:]
    } else {
      labelled = labels.onPages(sent, among: every.filter { !$0.isGone }, made: &made)
    }
    for index in sent.indices {
      let here = labelled[sent[index].id] ?? PageLabels.OnPage()
      (sent[index].number, sent[index].watermark) = (here.number, here.watermark)
      // The page itself may be as it was and have another number now.
      guard let old = beforePlaces[sent[index].id].map({ before[$0] }),
        old.number == here.number, old.watermark == here.watermark
      else {
        changes.pages.insert(sent[index].id)
        continue
      }
    }
  }
}

extension Page {
  /// Whether it has black that says nothing yet. Nobody asks that of a page that was deleted.
  fileprivate var waitsForWords: Bool { !isGone && hasBlind }
}
