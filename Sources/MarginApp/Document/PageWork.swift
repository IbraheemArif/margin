import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Pages as a whole: their order, which way up they are, and which of them are sent.

extension DocumentModel {
  /// What a command about pages acts on: the chosen ones, or the one that is open. Among all pages at a glance it is
  /// the one that the keys are at.
  public var chosenPages: [Page.ID] {
    let open = gridIsOpen ? gridHand.page ?? currentPage : currentPage
    let chosen = selectedPages.isEmpty ? Set([open].compactMap { $0 }) : selectedPages
    return chosen.compactMap { id in packet.index(of: id).map { ($0, id) } }.sorted { $0.0 < $1.0 }.map(\.1)
  }

  public func select(pages: Set<Page.ID>) {
    guard selectedPages != pages else { return }
    selectedPages = pages
  }

  public func movePages(_ ids: [Page.ID], to gap: Int) {
    let open = currentPage
    change(moves: true) { $0.move(ids, to: gap) }
    // The page that was in view goes on being the one, and may be out of sight where it went.
    if let open, ids.contains(open), currentPage != open { look(at: open) }
  }

  public func turnPages(_ ids: [Page.ID], by turn: QuarterTurn = QuarterTurn(1)) {
    endTyping()
    change(moves: true) { $0.turn(ids, by: turn) }
  }

  /// Returns false if nothing is left then that could be sent, which is said in the window.
  @discardableResult
  public func holdBack(_ ids: [Page.ID]) -> Bool {
    endTyping()
    return change(moves: true) { try $0.takeOut(ids) }
  }

  /// Deletes pages for good. There is no question, because undo is always in sight, and the file itself never changes.
  public func delete(pages ids: [Page.ID]) {
    endTyping()
    change(moves: true) { try $0.delete(pages: ids) }
  }

  /// Adds an empty page after a page, or after the one in view, as large as that one is.
  public func insertBlankPage(after page: Page.ID? = nil) {
    endTyping()
    var place: Int?
    change(moves: true) { packet in
      // Counted in the pages that are there by now. A place from before could be behind the last one.
      let before = (page ?? currentPage).flatMap { packet.index(of: $0) } ?? packet.pages.indices.last
      guard let before else { return }
      try packet.insert(.blank(packet.pages[before].size), at: before + 1)
      place = before + 1
    }
    if let place, packet.pages.indices.contains(place) { go(to: packet.pages[place].id) }
  }

  /// Puts back a page, or uncovers an area, and shows where it is.
  ///
  /// - Parameter gap: Where a page goes among the others, if not to where it was.
  public func putBack(_ id: HeldItem.ID, at gap: Int? = nil) {
    let covered = packet.page(with: id).flatMap { page in page[id].map { (page.id, $0.frame) } }
    uncovering([id]) { change(moves: true) { if let gap { $0.putBack(id, at: gap) } else { $0.putBack(id) } } }
    if let (page, area) = covered { look(at: page, area) } else { look(at: id) }
  }

  /// What was held back last and still is. Nobody knows the order of what was held back before the
  /// document was opened, so that is put back where it lies, where one sees what it is.
  var lastHeldBack: HeldItem.ID? { heldInOrder.last }

  /// Follows what is held back, whichever way it came about.
  func followHeldBack(_ changed: Set<Page.ID>) {
    var (before, now): ([HeldItem.ID], [(place: Int, held: [HeldItem.ID])]) = ([], [])
    for page in changed {
      let (old, new) = (heldBefore[page] ?? [], packet.heldBack(on: page))
      guard old != new else { continue }
      heldBefore[page] = new.isEmpty ? nil : new
      before += old
      if !new.isEmpty { now.append((packet.place(of: page) ?? 0, new)) }
    }
    // Of several at once the last one is the one furthest down.
    var held = now.sorted { $0.place < $1.place }.flatMap(\.held)
    if !before.isEmpty {
      let (old, new) = (Set(before), Set(held))
      heldInOrder.removeAll { old.contains($0) && !new.contains($0) }
      held.removeAll(where: old.contains)
    }
    heldInOrder += held
  }

  /// Adds PDFs and photos so that the first page of them becomes number `index`, in the order of their names, with 2
  /// before 10. All of them are one step for undo. What can't be added is said once, with the name of every file it is about.
  ///
  /// - Parameter goesThere: False if they were dropped where the person is looking.
  @discardableResult
  public func insert(_ files: [URL], at index: Int, goesThere: Bool = false) -> Task<Void, Never> {
    let files = files.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }
    return insert(files, at: index, goesThere: goesThere, besides: [])
  }

  /// - Parameters:
  ///   - others: What couldn't be added before these, to be said together.
  ///   - joins: They are joined with the file into one document, which begins as all of them together then.
  func insert(
    _ files: [URL], at index: Int, goesThere: Bool, besides others: [NotAdded], joins: Bool = false
  ) -> Task<Void, Never> {
    let running = Running()
    // More can be added while these are still being read, and each time has a message and a *Cancel* of its own.
    var (id, number) = (Self.adding, 1)
    while addings.contains(id) {
      number += 1
      id = "\(Self.adding) \(number)"
    }
    addings.insert(id)
    let work = Task { [weak self, id] in
      defer { self?.addings.remove(id) }
      var read: [(name: String, file: AddedFile)] = []
      var refused = others
      let words = Words.current.pages
      // A large one, or one on a slow disk, takes longer than anybody would wait for without a word.
      let saying = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        let (title, progress) = running.saying
        self?.show(.working(title, id: id, progress: progress) { running.task?.cancel() })
      }
      defer { saying.cancel() }
      for (number, file) in files.enumerated() {
        let name = file.title
        running.saying =
          files.count == 1
          ? (words.adding([name]), nil)
          : (words.addingOne(name, number + 1, files.count), Double(number) / Double(files.count))
        _ = self?.messages.resay(
          id, running.saying.title, nil, button: nil, progress: running.saying.progress)
        do { read.append((name, try await AddedFile(reading: file))) } catch {
          // Whoever stopped it wants none of them.
          if Task.isCancelled { return }
          refused.append((name, error))
        }
      }
      saying.cancel()
      guard !Task.isCancelled, let self, await self.sheetIsClosed(), !Task.isCancelled else { return }
      let new = self.put(read, at: index, goesThere: goesThere, joins: joins, &refused)
      self.sayNotAdded(refused, id: id)
      if refused.isEmpty, !goesThere, !joins { self.sayAdded(new, id: id) }
    }
    running.task = work
    return work
  }

  /// Files that are being read, for the message that can stop it.
  @MainActor private final class Running {
    var task: Task<Void, Never>?
    var saying: (title: String, progress: Double?) = ("", nil)
  }

  private static let adding = "adding"

  /// They went where nobody sees them on the paper just now.
  private func sayAdded(_ new: [Page.ID], id: String) {
    guard let first = new.first, let index = packet.index(of: first), let desk, !gridIsOpen,
      !new.contains(where: desk.sees)
    else { return }
    let words = Words.current.pages
    say(words.added(new.count, index), id: id, button: words.showAdded) { [weak self] in
      if self?.page(first) != nil { self?.go(to: first) }
    }
  }

  private func put(
    _ files: [(name: String, file: AddedFile)], at index: Int, goesThere: Bool, joins: Bool,
    _ refused: inout [NotAdded]
  ) -> [Page.ID] {
    let before = Set(packet.pages.map(\.id))
    let gesture = Packet.Gesture()
    change(moves: true) { packet in
      var place = min(index, packet.pages.count)
      for (name, file) in files {
        let count = packet.pages.count
        do { try file.insert(in: &packet, at: place, during: gesture) } catch {
          refused.append((name, error))
        }
        place += packet.pages.count - count
      }
    }
    let new = packet.pages.filter { !before.contains($0.id) }
    if joins, !new.isEmpty { beginning = original.joined(with: new) }
    if goesThere, let first = new.first { go(to: first.id) }
    return new.map(\.id)
  }

  private func sayNotAdded(_ refused: [NotAdded], id: String) {
    if refused.isEmpty { unsay(id) } else { show(Self.notAdded(refused, id: id)) }
  }

  static func notAdded(_ refused: [NotAdded], id: String = adding) -> Notice {
    let words = Words.current.pages
    var reasons: [(why: String, names: [String])] = []
    for (name, why) in refused {
      let why = why as? Problem == .locked ? words.lockedDetail : why.localizedDescription
      if let index = reasons.firstIndex(where: { $0.why == why }) {
        reasons[index].names.append(name)
      } else {
        reasons.append((why, [name]))
      }
    }
    let detail =
      reasons.count == 1
      ? reasons[0].why
      : reasons.prefix(3).map { words.notAddedBecause($0.names, $0.why) }.joined(separator: "\n")
    return Notice(Words.Saying(words.notAdded(refused.map(\.name)), detail), id: id)
  }
}

/// A file that can't be put among the pages, and why.
typealias NotAdded = (name: String, why: any Error)

extension DocumentModel {
  /// Goes to a page that was chosen at the left.
  public func go(to page: Page.ID) {
    (currentPage, findStart) = (page, nil)
    desk?.reveal(page, nil, isGentle: true)
  }

  public func goToPage(after step: Int) {
    guard let index = currentPage.flatMap({ packet.index(of: $0) }) else { return }
    go(to: packet.pages[min(max(index + step, 0), packet.pages.count - 1)].id)
  }
}

/// A file that can be put among the pages.
enum AddedFile: Sendable {
  case pdf(SourceFile)
  case photo(PagePicture, Original)

  /// Reads it on a thread that nothing else waits for.
  init(reading url: URL) async throws {
    self = try await DiskThreads.read {
      SilentDisk.isAsked(url)
      let isOpen = url.startAccessingSecurityScopedResource()
      defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
      if try url.isPDF { return .pdf(try SourceFile(opening: url)) }
      let data = try Data(readingLimited: url)
      let picture = try PagePicture(readingPhoto: data)
      return .photo(picture, Original(url, holding: data, shownAs: picture))
    }
  }

  func insert(in packet: inout Packet, at index: Int, during gesture: Packet.Gesture) throws {
    switch self {
    case .pdf(let file): try packet.insert(file, at: index, during: gesture)
    case .photo(let picture, let file):
      try packet.insert(picture, at: index, during: gesture)
      packet.protect(file)
    }
  }
}

extension PagePicture {
  /// For a file that isn't a PDF. If it isn't a picture either, nobody knows what it was meant to be.
  convenience init(readingPhoto file: Data) throws {
    do { try self.init(reading: file) } catch Problem.unreadablePicture { throw Problem.unreadable }
  }
}

extension URL {
  /// By what is in the file, because a name can say anything.
  var isPDF: Bool {
    get throws {
      let file = try FileHandle(forReadingFrom: self)
      defer { try? file.close() }
      // Readers accept a little rubbish before the header.
      let start = try file.read(upToCount: 1024) ?? Data()
      return start.range(of: Data("%PDF-".utf8)) != nil
    }
  }
}

extension Data {
  /// Doesn't begin to read a file that is too large to be used.
  init(readingLimited url: URL) throws {
    let size = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize
    guard let size, size <= Limits.fileBytes else { throw Problem.fileTooLarge }
    try self.init(contentsOf: url)
  }
}
