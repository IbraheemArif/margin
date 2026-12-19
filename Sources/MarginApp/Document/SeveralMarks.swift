import CoreGraphics
import Foundation
import MarginCore

// Several marks at once: picking them, and what can be done with all of them.

extension DocumentModel {
  /// The marks that are selected, from the first page to the last and from the lowest to the
  /// topmost.
  var pickedMarks: [(page: Page, mark: Mark)] {
    var found: [(page: Page, mark: Mark)] = []
    // Asked with every report of the pointer. There can be hundreds of pages after the last one.
    for page in packet.pages where found.count < selectedMarks.count {
      guard page.marks.contains(where: { selectedMarks.contains($0.id) }) else { continue }
      found += page.layers.filter { selectedMarks.contains($0.id) }.map { (page, $0) }
    }
    return found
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
