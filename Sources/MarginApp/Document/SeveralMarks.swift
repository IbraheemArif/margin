import CoreGraphics
import Foundation
import MarginCore

// Several marks at once: picking them, and what can be done with all of them.

extension DocumentModel {
  /// The marks that are selected, from the first page to the last and from the lowest to the
  /// topmost.
  var pickedMarks: [(page: Page, mark: Mark)] {
    guard !selectedMarks.isEmpty else { return [] }
    return packet.pages.flatMap { page in
      page.layers.filter { selectedMarks.contains($0.id) }.map { (page, $0) }
    }
  }

  /// The ones that can go anywhere. An answer belongs to its blank.
  var looseMarks: [Mark.ID] { pickedMarks.map(\.mark).filter { $0.answer == nil }.map(\.id) }

  /// Adds a mark to the ones that are selected, or takes it out again.
  public func pick(_ mark: Mark.ID) {
    guard selectedMarks.remove(mark) == nil else {
      desk?.handChanged()
      return
    }
    endTyping()
    wordSelection = nil
    selectedMarks.insert(mark)
    if selectedMark == mark { takeStyle(of: mark) }
    desk?.handChanged()
  }

  public func duplicateSelected() {
    let marks = looseMarks
    guard !marks.isEmpty else { return }
    let gesture = Packet.Gesture()
    var twins: [Mark.ID] = []
    change { packet in
      for mark in marks { twins.append(try packet.duplicate(mark: mark, during: gesture)) }
    }
    selectedMarks = Set(twins)
    desk?.handChanged()
  }
}
