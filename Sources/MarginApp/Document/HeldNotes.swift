import MarginCore
import MarginUI

extension DocumentModel {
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
