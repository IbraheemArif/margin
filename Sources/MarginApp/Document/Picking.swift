import MarginCore
import MarginUI

// Some of the pages become a PDF of their own. They are picked among all pages at a glance, and nothing here ever changes
// the document.

struct Picking: Equatable {
  /// Those that go into the new PDF, which has them in the order of the document.
  var pages: Set<Page.ID> = []
  /// The page that was clicked last. With Shift everything from there on is picked.
  var last: Page.ID?
  /// The numbers as somebody typed them, until a click says something else.
  var typed: String?
  /// A name that somebody gave. Otherwise it says which pages they are.
  var name: String?
  /// What became of the one before, until the next page is picked.
  var said: String?
  /// Those that were picked although they are left out, when all of it was put away.
  var leftOut: Set<Page.ID> = []
}

extension DocumentModel {
  func beginPicking() {
    guard sheet == nil else { return }
    endTyping()
    endCropping()
    endHiding()
    takeLabels()
    select(pages: [])
    gridIsOpen = true
    // Whoever left without a PDF finds everything as it was. *None* begins anew. Only what was left out since then isn't
    // picked any more: it was picked when it was to go with the others.
    var again = lastPicking ?? Picking()
    again.pages = again.pages.filter { packet.index(of: $0) != nil || again.leftOut.contains($0) }
    (again.typed, again.said, again.leftOut) = (nil, nil, [])
    picking = again
    followPicking()
  }

  /// What is shown among all pages at a glance. Pages that were left out can be picked as well.
  var gridPages: [Page] { picking == nil ? packet.pages : packet.pagesInOrder }

  /// The pages by their names, also those that were left out.
  private var orderedPages: [Page.ID] {
    packet.heldPageCount == 0 ? faces.map(\.id) : packet.pagesInOrder.map(\.id)
  }

  /// One of them, and its place there. Nearly always no page is left out, and nobody has to go through all of them.
  func gridPage(_ id: Page.ID) -> Page? { packet.page(id) ?? gridIndex(of: id).map { gridPages[$0] } }
  func gridIndex(of id: Page.ID) -> Int? {
    guard picking != nil, packet.heldPageCount > 0 else { return packet.index(of: id) }
    return gridPages.firstIndex { $0.id == id }
  }

  /// The pages aren't at a glance any more.
  func putAwayPicking() {
    guard var last = picking else { return }
    last.leftOut = last.pages.filter { packet.index(of: $0) == nil }
    (lastPicking, picking) = (last, nil)
  }

  // MARK: Which pages

  /// - Parameter isRow: Everything from the last one to here, and not only this one.
  func pickPage(_ id: Page.ID, isRow: Bool = false) {
    guard let picking else { return }
    var pages = picking.pages
    let order = orderedPages
    if isRow, let start = picking.last.flatMap(order.firstIndex(of:)), let end = order.firstIndex(of: id) {
      pages.formUnion(order[min(start, end)...max(start, end)].filter { packet.index(of: $0) != nil || $0 == id })
    } else {
      pages.formSymmetricDifference([id])
    }
    pickPages(pages)
    self.picking?.last = id
  }

  /// These and no others.
  func pickPages(_ pages: Set<Page.ID>) {
    guard let picking, picking.pages != pages || picking.typed != nil else { return }
    self.picking?.pages = pages
    self.picking?.typed = nil
    self.picking?.said = nil
  }

  /// All that would go into a copy. A page that somebody left out is only picked by itself: by a click, by a drag over it
  /// or by its own number.
  func pickAll() { pickPages(Set(faces.map(\.id))) }

  /// The numbers of those that are picked although they are left out otherwise.
  var leftOutButPicked: [Int] {
    guard packet.heldPageCount > 0 else { return [] }
    return numbers(of: pickedPages.filter { packet.index(of: $0) == nil })
  }

  private var leftOutNumbers: Set<Int> { Set(numbers(of: packet.heldPages.map(\.id))) }

  /// The numbers in the field go along with the clicks, and the other way round.
  var pickedNumbers: String {
    get { picking?.typed ?? PickedNumbers.text(of: numbers(of: pickedPages), leftOut: leftOutNumbers) }
    set {
      guard newValue != pickedNumbers else { return }
      let order = orderedPages
      let pages = read(newValue).numbers.map { order[$0 - 1] }
      pickPages(Set(pages))
      picking?.typed = newValue
      picking?.said = nil
    }
  }

  var pickProblem: PickedNumbers.Problem? { picking?.typed.flatMap { read($0).problem } }

  /// Nothing more is typed for now. What was understood is written the way the app writes it.
  func endTypingNumbers() { if pickProblem == nil { picking?.typed = nil } }

  private func read(_ text: String) -> PickedNumbers {
    PickedNumbers(text, of: packet.pageCount, leftOut: leftOutNumbers, all: Words.current.picking.all)
  }

  /// In the order of the document.
  private var pickedPages: [Page.ID] {
    guard let picking, !picking.pages.isEmpty else { return [] }
    return orderedPages.filter(picking.pages.contains)
  }

  /// The picked pages, for everything that makes a copy while they are on the screen. Nil if it is about the document.
  var pagesPicked: [Page.ID]? {
    let pages = pickedPages
    return pages.isEmpty ? nil : pages
  }

  /// Pages have come or gone. They may while they are picked, such as with Undo.
  func followPicking() {
    guard let picking else { return }
    let left = picking.pages.intersection(orderedPages)
    if left != picking.pages { pickPages(left) }
  }

  // MARK: The new PDF

  var usualNameOfPicked: String {
    pickedPages.isEmpty ? "" : Words.current.look.part(name, numbers(of: pickedPages))
  }

  var nameOfPicked: String {
    let given = picking?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return given.isEmpty ? usualNameOfPicked : given
  }

  func sendPicked(_ aim: MarginUI.LastLook.Aim) {
    if let pagesPicked { send(aim: aim, only: pagesPicked) }
  }

  /// A PDF of these pages has gone, and the next one begins with none picked. Returns false if other pages are picked by
  /// now, or none ever were.
  func wentFromPicking(_ pages: [Page.ID], _ saying: String) -> Bool {
    guard let picking, !pages.isEmpty, picking.pages == Set(pages) else { return false }
    self.picking = Picking(said: saying)
    return true
  }

  // MARK: Numbers

  /// What pages are called by in a copy of some of them: the numbers under them in the window. Those that were left out
  /// have one only where all pages are seen together.
  func numbers(of pages: [Page.ID]) -> [Int] {
    let isTogether = picking != nil || pages.contains { packet.index(of: $0) == nil }
    guard isTogether, packet.heldPageCount > 0, !pages.isEmpty else {
      return pages.compactMap { packet.index(of: $0) }.map { $0 + 1 }
    }
    // Looked up, because all of thousands of pages may be picked.
    let numbers = Dictionary(orderedPages.enumerated().map { ($1, $0 + 1) }, uniquingKeysWith: { first, _ in first })
    return pages.compactMap { numbers[$0] }
  }
}
