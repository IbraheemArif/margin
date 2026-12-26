import AppKit
import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import PDFKit

// What the document holds: its chapters, the person's bookmarks, and all they marked and wrote.

/// A line of the table of contents that a PDF brings along.
struct Chapter: Equatable, Sendable {
  let title: String
  let level: Int
  /// Counted from 0 in its file.
  let page: Int
}

extension SourceFile {
  private static let mostChapters = 3_000
  /// Also those without a title or a page. A small file can have the same entries under each other many times over, and
  /// millions of them in all.
  private static let mostVisits = 20_000

  func chapters() -> [Chapter] {
    withPage(0) { page -> [Chapter] in
      guard let document = page.document, let root = document.outlineRoot else { return [] }
      var found: [Chapter] = []
      var visits = 0
      func read(_ outline: PDFOutline, _ level: Int) {
        guard level < 8 else { return }
        for index in 0..<outline.numberOfChildren {
          visits += 1
          guard found.count < Self.mostChapters, visits <= Self.mostVisits, !Task.isCancelled else { return }
          guard let child = outline.child(at: index) else { continue }
          let goal = child.destination?.page ?? (child.action as? PDFActionGoTo)?.destination.page
          let title = (child.label ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
          if let goal, !title.isEmpty {
            let place = document.index(for: goal)
            if place != NSNotFound {
              found.append(Chapter(title: String(title.prefix(200)), level: level, page: place))
            }
          }
          read(child, level + 1)
        }
      }
      read(root, 0)
      return found
    } ?? []
  }
}

extension DocumentModel {
  /// Looks for chapters in files that weren't asked yet.
  func readChapters() {
    for file in packet.sources where chapters[ObjectIdentifier(file)] == nil {
      chapters[ObjectIdentifier(file)] = []
      Task { [weak self] in
        guard let found = try? await aside(at: .utility, { file.chapters() }), !found.isEmpty, let self else { return }
        chapters[ObjectIdentifier(file)] = found
        desk?.handChanged()
      }
    }
  }

  /// The chapters where their pages are now, and the bookmarks among them.
  var contents: [(item: IndexItem, page: Page.ID)] {
    var all = orderedContents
    let (here, end) = linesUpToHere(among: all)
    if let current = all[..<end].lastIndex(where: { !$0.isBookmark }) { all[current].item.isCurrent = true }
    for index in all[..<end].indices.reversed() {
      guard all[index].number == here else { break }
      if all[index].isBookmark { all[index].item.isInView = true }
    }
    return all.map { ($0.item, packet.pages[$0.number].id) }
  }

  /// The last chapter that begins on the page in view or before it.
  private func currentChapter(among all: [ContentsLine]) -> Int? {
    all[..<linesUpToHere(among: all).end].lastIndex { !$0.isBookmark }
  }

  /// The number of the page in view, and how many lines are about it or a page before it.
  private func linesUpToHere(among all: [ContentsLine]) -> (here: Int, end: Int) {
    let here = currentPage.flatMap { packet.index(of: $0) } ?? 0
    var (low, high) = (0, all.count)
    while low < high {
      let middle = (low + high) / 2
      if all[middle].number <= here { low = middle + 1 } else { high = middle }
    }
    return (here, low)
  }

  struct ContentsLine {
    /// Of its page, from 0.
    let number: Int
    let isBookmark: Bool
    var item: IndexItem
  }

  /// All of them in their order. It is asked for each page that comes into view, and made again only when a page, a
  /// chapter or a bookmark has come, gone or moved.
  private var orderedContents: [ContentsLine] {
    let change = known.contentsChange
    if let keptContents, keptContents.change == change { return keptContents.lines }
    let lines = makeContents()
    keptContents = (change, lines)
    return lines
  }

  private func makeContents() -> [ContentsLine] {
    var places: [ObjectIdentifier: [Int: Int]] = [:]
    for (number, page) in packet.pages.enumerated() {
      guard let (file, index) = page.source else { continue }
      places[ObjectIdentifier(file), default: [:]][index] = number
    }
    var all: [ContentsLine] = []
    for file in packet.sources {
      let key = ObjectIdentifier(file)
      for (count, chapter) in (chapters[key] ?? []).enumerated() {
        guard let number = places[key]?[chapter.page] else { continue }
        all.append(
          ContentsLine(
            number: number, isBookmark: false,
            item: IndexItem(
              id: "\(key.hashValue) \(count)", kind: .chapter(level: chapter.level), title: chapter.title,
              page: number + 1)))
      }
    }
    for (number, page) in packet.pages.enumerated() where bookmark(on: page) != nil {
      all.append(
        ContentsLine(
          number: number, isBookmark: true,
          item: IndexItem(
            id: "bookmark \(page.id)", kind: .bookmark,
            title: pageTitles[page.id].flatMap { $0.isEmpty ? nil : $0 } ?? Words.current.pages.page(number + 1),
            page: number + 1)))
    }
    // As they come in the document. A bookmark stands before the chapter that begins on its page.
    return all.enumerated().sorted {
      ($0.element.number, $0.element.isBookmark ? 0 : 1, $0.offset) < (
        $1.element.number, $1.element.isBookmark ? 0 : 1, $1.offset
      )
    }.map(\.element)
  }

  /// The chapter that is being read, for the line under the number of the page.
  var chapterInView: String? {
    guard chapters.values.contains(where: { !$0.isEmpty }) else { return nil }
    let all = orderedContents
    return currentChapter(among: all).map { all[$0].item.title }
  }

  /// All highlights and remarks, from the first page to the last and from the top of each to its foot.
  var markedItems: [(item: IndexItem, mark: Mark.ID)] {
    known.notes { packet.index(of: $0) }.own.compactMap { packet.index(of: $0.page) }.flatMap { number in
      let page = packet.pages[number]
      return page.marks.filter { $0.highlight != nil || $0.remark != nil }
        .sorted { ($0.frame.maxY, -$0.frame.minX) > ($1.frame.maxY, -$1.frame.minX) }
        .map { mark in
          let quote = mark.isPlace ? nil : quote(of: mark, on: page)
          let item = IndexItem(
            id: "mark " + mark.id.uuidString, kind: .mark(quote: quote, remark: mark.remark), title: quote ?? "",
            page: number + 1)
          return (item, mark.id)
        }
    }
  }

  /// Opens the contents or the notes, or closes both.
  public func openIndex(_ tab: IndexTab?) {
    if tab != nil {
      leaveGrid()
      marginRule.ask()
    }
    if tab == nil || tab != .found { foundListIsClosed = true }
    if tab == .found {
      foundListIsClosed = false
      indexTab = nil
      return
    }
    endTyping()
    indexTab = tab
    if tab == .marks { readMarkedPages() }
    if tab == .contents { readTitlesOfBookmarks() }
  }

  /// What lies in the place of the notes. While someone looks for words, that is the list of where they are.
  public var shownIndex: IndexTab? {
    indexTab ?? (find.isOpen && foundPlaces.count > 1 && !foundListIsClosed ? .found : nil)
  }

  var foundItems: [IndexItem] {
    let current = if case .found(let current, _) = find.result { current - 1 } else { -1 }
    return foundPlaces.enumerated().map { index, place in
      IndexItem(
        id: "found \(index)", kind: .found(before: place.before, after: place.after), title: place.text,
        page: packet.index(of: place.page).map { $0 + 1 } ?? 0, isCurrent: index == current)
    }
  }

  // MARK: Bookmarks

  /// A bookmark is a place on a page with nothing beside it.
  private func bookmark(on page: Page) -> Mark? { page.marks.first { $0.isPlace && $0.remark == nil } }

  public var isBookmarked: Bool { currentPage.flatMap { page($0) }.flatMap(bookmark) != nil }

  public func toggleBookmark() {
    guard let page = currentPage.flatMap({ page($0) }) else { return }
    if let mark = bookmark(on: page) {
      change { $0.delete(marks: [mark.id]) }
    } else {
      let area = CGRect(x: max(page.size.width - 24, 0), y: max(page.size.height - 24, 0), width: 16, height: 16)
      change { try $0.add(Mark(.place(area)), to: page.id) }
    }
    if indexTab == .contents { readTitlesOfBookmarks() }
    desk?.handChanged()
  }

  /// A bookmark is called by what stands first on its page, as a page is that was left out.
  private func readTitlesOfBookmarks() {
    let unknown = packet.pages.filter { pageTitles[$0.id] == nil && bookmark(on: $0) != nil }
    guard !unknown.isEmpty else { return }
    for page in unknown { pageTitles[page.id] = "" }
    Task { [engines, weak self] in
      for page in unknown {
        let words = (try? await engines.pages.bareWords(on: page)) ?? []
        guard let self else { return }
        let line = words.prefix { $0.line == words.first?.line }.map(\.text)
        if !line.isEmpty { pageTitles[page.id] = line.joined(separator: " ") }
      }
    }
  }

  // MARK: Copying them

  /// Everything the person marked and wrote, as a text for elsewhere.
  var marksAsText: String {
    var lines: [String] = []
    var page = 0
    for (item, _) in markedItems {
      if item.page != page {
        page = item.page
        lines.append((lines.isEmpty ? "" : "\n") + Words.current.pages.page(page))
      }
      guard case .mark(let quote, let remark) = item.kind else { continue }
      if let quote { lines.append("“\(quote)”") }
      if let remark { lines.append((quote == nil ? "" : "  ") + remark) }
    }
    return lines.joined(separator: "\n")
  }

  /// Reads every page that something is highlighted on, so that the words are known and not only those in view.
  func readMarkedPages() {
    for page in packet.pages where page.marks.contains(where: { $0.highlight != nil }) { texts.read(page) }
  }
}
