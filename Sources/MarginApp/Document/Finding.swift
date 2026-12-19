import Foundation
import MarginCore
import MarginUI

// Finding words.

extension DocumentModel {
  public func openFind() {
    endTyping()
    find.isOpen = true
  }

  public func setFind(_ state: FindState) { find = state }

  func findChanged(from old: FindState) {
    if !find.isOpen, old.isOpen {
      finding?.cancel()
      let last = currentFound
      foundPlaces = []
      find.text = ""
      find.result = .idle
      // What was found stays selected, so that it can be copied, marked or extended with the keys.
      if tool == nil, let last { select(last) }
      desk?.handChanged()
      return
    }
    guard find.text != old.text else { return }
    look(for: find.text)
  }

  /// The pages are others now, or lie differently, so what was found stands somewhere else. The paper
  /// stays where it is.
  func lookAgain() {
    guard find.isOpen, !find.text.isEmpty else { return }
    let last = currentFound
    foundPlaces = []
    look(for: find.text, stayingAt: last, goesThere: false)
    desk?.handChanged()
  }

  private func look(
    for text: String, stayingAt last: FoundPlace? = nil, goesThere: Bool = true
  ) {
    finding?.cancel()
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
      foundPlaces = []
      find.result = .idle
      desk?.handChanged()
      return
    }
    find.result = .looking
    let pages = packet.pages
    finding = Task { [engines, weak self] in
      // Waits for the next letter, so that only the last word is looked for.
      try? await Task.sleep(for: .milliseconds(120))
      guard !Task.isCancelled else { return }
      let found = (try? await engines.pages.places(of: text, in: pages)) ?? []
      guard !Task.isCancelled, let self, self.find.text == text else { return }
      self.foundPlaces = found
      guard !found.isEmpty else {
        self.find.result = .nothing
        self.desk?.handChanged()
        return
      }
      // Begins where the person is, and not at the beginning of the document.
      let current = self.currentPage.flatMap { self.packet.index(of: $0) } ?? 0
      let first = found.firstIndex { (self.packet.index(of: $0.page) ?? 0) >= current } ?? 0
      let same = last.flatMap { found.firstIndex(of: $0) }
      self.goToFound(same ?? first, goesThere: goesThere)
    }
  }

  public func findStep(_ step: FindStep) {
    guard case .found(let current, let total) = find.result, total > 0 else { return }
    goToFound((current - 1 + (step == .next ? 1 : -1) + total) % total)
  }

  public var currentFound: FoundPlace? {
    guard case .found(let current, _) = find.result, foundPlaces.indices.contains(current - 1)
    else { return nil }
    return foundPlaces[current - 1]
  }

  private func goToFound(_ index: Int, goesThere: Bool = true) {
    find.result = .found(current: index + 1, total: foundPlaces.count)
    desk?.handChanged()
    guard goesThere else { return }
    let place = foundPlaces[index]
    desk?.reveal(place.page, place.areas.first, isGentle: true)
  }
}
