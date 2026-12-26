import Foundation
import MarginCore
import MarginUI

// What is different from another version of the same document, beside each place.

extension DocumentModel {
  /// - Parameter file: The version from before. It is only read.
  func compare(with file: URL) {
    endTyping()
    comparing?.cancel()
    let words = Words.current.comparing
    let (pages, id) = (packet.pages, Self.comparison)
    comparedLooks = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0.look) })
    show(.working(words.working, id: id) { [weak self] in self?.endComparing() })
    comparing = Task { [weak self, engines] in
      do {
        let old = try await DiskThreads.read {
          SilentDisk.isAsked(file)
          let isOpen = file.startAccessingSecurityScopedResource()
          defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
          return Packet(try SourceFile(opening: file))
        }
        self?.protect(old.originals)
        let found = try await Differences.between(old.pages, and: pages, with: engines.pages)
        guard let self, !Task.isCancelled else { return }
        self.differences = found
        // Nobody could see them under all pages at a glance.
        if !found.isEmpty {
          self.leaveGrid()
          self.marginRule.ask()
        }
        self.desk?.handChanged()
        let name = file.deletingPathExtension().lastPathComponent
        guard let first = found.first else { return self.say(words.none, words.noneDetail(name), id: id) }
        var shown = Notice(
          Words.Saying(words.found(found.count), words.from(name)), .lasting, id: id, button: words.done
        ) { [weak self] _ in self?.endComparing() }
        // Escape is the same as *Done*. Without the message nothing else would take the notes away.
        shown.onClose = { [weak self] in self?.endComparing() }
        self.show(shown)
        self.desk?.reveal(first.page, first.areas.first, isGentle: true)
      } catch is CancellationError {} catch {
        guard !Task.isCancelled else { return }
        self?.unsay(id)
        let name = file.deletingPathExtension().lastPathComponent
        let why = error as? Problem == .locked ? Words.current.pages.lockedDetail : error.localizedDescription
        self?.say(words.failed(name), why, kind: .problem, id: "notCompared")
      }
    }
  }

  /// No copy may be saved over the other version either, also after this document was closed and opened again.
  private func protect(_ files: [Original]) {
    adjust { packet in
      packet.protect(files)
    }
    if saver.document != nil { saver.changed() }
  }

  func endComparing() {
    comparing?.cancel()
    unsay(Self.comparison)
    guard !differences.isEmpty else { return }
    differences = []
    desk?.handChanged()
  }

  /// On a page that was turned, cropped or straightened since, they would lie beside what they are about.
  func followComparing(_ changed: Set<Page.ID>) {
    guard !comparedLooks.isEmpty else { return }
    let isOutdated = changed.contains { id in
      if let look = comparedLooks[id], let page = page(id) { page.look != look } else { false }
    }
    guard isOutdated else { return }
    comparedLooks = [:]
    endComparing()
  }

  private static let comparison = "comparison"

  var differenceNotes: [PageNotes] {
    differenceFacts.enumerated().compactMap { number, fact in
      guard case .comment(let page, _, _) = fact.target else { return nil }
      return same(PageNotes([fact], on: page), .difference(number))
    }
  }

  private var differenceFacts: [NoteFact] {
    let words = Words.current.comparing
    var last: (page: Page.ID, area: CGRect)?
    return differences.enumerated().compactMap { number, change in
      guard var area = change.areas.first, page(change.page) != nil else { return nil }
      // Words of one line aren't all as high, and their notes stay in the order in which one reads.
      if let last, last.page == change.page, abs(last.area.midY - area.midY) < area.height * 0.5 {
        area.origin.y = last.area.midY - area.height / 2
      }
      last = (change.page, area)
      let title = change.before.isEmpty ? words.added : change.after.isEmpty ? words.removed : words.changed
      let text =
        change.before.isEmpty || change.after.isEmpty
        ? "“" + change.before + change.after + "”" : words.wasAndIs(change.before, change.after)
      return NoteFact(
        target: .comment(change.page, 100_000 + number, area), title: title,
        beside: .area(area, page: change.page), isCounted: false,
        own: .comment(text))
    }
  }
}
