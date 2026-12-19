import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Pages as a whole: their order, which way up they are, and which of them are sent.

extension DocumentModel {
  /// What a command about pages acts on: the chosen ones, or the one that is open.
  public var chosenPages: [Page.ID] {
    let chosen =
      selectedPages.isEmpty ? Set([currentPage].compactMap { $0 }) : selectedPages
    return packet.pages.map(\.id).filter(chosen.contains)
  }

  public func select(pages: Set<Page.ID>) {
    guard selectedPages != pages else { return }
    selectedPages = pages
  }

  public func movePages(_ ids: [Page.ID], to gap: Int) {
    change(moves: true) { $0.move(ids, to: gap) }
  }

  public func turnPages(_ ids: [Page.ID], by turn: QuarterTurn = QuarterTurn(1)) {
    endTyping()
    change(moves: true) { $0.turn(ids, by: turn) }
  }

  public func holdBack(_ ids: [Page.ID]) {
    endTyping()
    change(moves: true) { try $0.takeOut(ids) }
  }

  /// Puts back a page, or uncovers an area.
  public func putBack(_ id: HeldItem.ID) {
    change(moves: true) { $0.putBack(id) }
    if let page = page(id) { desk?.reveal(page.id, nil, isGentle: true) }
  }

  public func straighten(_ id: Page.ID) {
    guard let page = page(id) else { return }
    Task { [engines, weak self] in
      do {
        guard let straight = try await engines.pages.straightened(page) else {
          self?.say("This page is straight already.")
          return
        }
        self?.change(moves: true) {
          try $0.replace(
            id, with: straight.picture, size: straight.size, movingMarksBy: straight.move)
        }
      } catch { self?.show(error) }
    }
  }

  /// Adds PDFs and photos so that the first page of them becomes number `index`. All of them are one
  /// step for undo.
  @discardableResult
  public func insert(_ files: [URL], at index: Int) -> Task<Void, Never> {
    Task { [weak self] in
      let gesture = Packet.Gesture()
      var place = index
      for file in files {
        do {
          let added = try await AddedFile(reading: file)
          guard let self else { return }
          place += self.insert(added, at: place, during: gesture)
        } catch Problem.locked {
          self?.say(
            "“\(file.lastPathComponent)” is locked, so it can’t be added.",
            "Open it by itself, and send yourself a copy without a password.", kind: .problem)
        } catch { self?.show(error) }
      }
    }
  }

  private func insert(_ added: AddedFile, at index: Int, during gesture: Packet.Gesture) -> Int {
    let before = packet.pages.count
    change(moves: true) { packet in
      switch added {
      case .pdf(let file): try packet.insert(file, at: min(index, before), during: gesture)
      case .photo(let picture, let url):
        try packet.insert(picture, at: min(index, before), during: gesture)
        packet.protect(url)
      }
    }
    return packet.pages.count - before
  }
}

extension DocumentModel {
  /// Goes to a page that was chosen at the left.
  public func go(to page: Page.ID) {
    currentPage = page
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
  case photo(PagePicture, URL)

  /// Reads it away from the main thread.
  init(reading url: URL) async throws {
    self = try await Task.detached(priority: .userInitiated) {
      let isOpen = url.startAccessingSecurityScopedResource()
      defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
      if try url.isPDF { return .pdf(try SourceFile(opening: url)) }
      return .photo(try PagePicture(reading: Data(readingLimited: url)), url)
    }.value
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
