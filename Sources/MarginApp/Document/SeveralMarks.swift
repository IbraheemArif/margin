import CoreGraphics
import Foundation
import MarginCore

// Several marks at once: picking them, and what can be done with all of them.

extension DocumentModel {
  /// The marks that are selected, from the first page to the last and from the lowest to the
  /// topmost.
  var pickedMarks: [(page: Page, mark: Mark)] {
    // Asked with every report of the pointer.
    let pages = Set(selectedMarks.compactMap { packet.index(ofPageWith: $0) }).sorted()
    return pages.flatMap { index in
      let page = packet.pages[index]
      return page.layers.filter { selectedMarks.contains($0.id) }.map { (page, $0) }
    }
  }

  /// The ones that can go anywhere. An answer belongs to its blank, and a highlight to its words.
  var movableMarks: [Mark.ID] { pickedMarks.map(\.mark).filter(\.canBeMoved).map(\.id) }

  /// Adds a mark to the ones that are selected, or takes it out again.
  public func pick(_ mark: Mark.ID) {
    guard selectedMarks.remove(mark) == nil else {
      desk?.handChanged()
      return
    }
    endTyping()
    wordSelection = nil
    selectedMarks.insert(mark)
    desk?.handChanged()
  }

  public func duplicateSelected() {
    let marks = movableMarks
    guard !marks.isEmpty else { return }
    let gesture = Packet.Gesture()
    var twins: [Mark.ID] = []
    change { packet in
      twins = try packet.duplicate(marks: marks, during: gesture)
      try lookUnder(twins, in: &packet, during: gesture)
    }
    selectedMarks = Set(twins)
    desk?.handChanged()
  }
}
