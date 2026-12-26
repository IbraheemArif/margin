import AppKit
import SwiftUI
import Testing

@testable import MarginUI

/// The list of private details in the margin, as VoiceOver reads it.
extension AccessibilityTests {
  private func list(_ stage: PrivateList.Stage, isGoing: Bool = false) -> [Element] {
    let details: [PrivateList.Detail] = [
      .init("4471 0932 8", kind: .number, tick: .some, places: 24, covered: 23),
      .init("BSB 000-417", kind: .number, tick: .all, places: 8, covered: 8, current: 3, isCurrent: true),
      .init("Nora Ellis", kind: .name, tick: .none, places: 1, covered: 0),
      .init("3 May 2026", kind: .date, tick: .none, places: 2, covered: 0),
    ]
    let kinds: [PrivateList.Kind] = [
      .init(.number, tick: .some, places: 32, covered: 31, isOpen: true, details: 0..<2),
      .init(.name, tick: .none, places: 1, covered: 0, isOpen: true, details: 2..<3),
      .init(.date, tick: .none, places: 2, covered: 0, isOpen: true, details: 3..<4),
      .init(.amount, tick: .none, places: 352, covered: 0, isOpen: false, details: 4..<200),
    ]
    return elements(
      of: MarginSheet {
        PrivateList(
          stage, kinds: stage == .found ? kinds : [],
          chosen: .init(
            details: stage == .found ? 2 : 0, places: stage == .found ? 31 : 0, isWhole: stage != .found,
            staying: [.init(.number, count: 1), .init(.name, count: 1), .init(.date, count: nil)]),
          current: 1, isGoing: isGoing, detail: { details[$0 % 4] },
          actions: .init(
            tickKind: { _ in }, tickOnly: { _ in }, open: { _ in }, tick: { _ in }, show: { _, _ in }, hide: {},
            cancel: {})
        )
        .padding(.leading, Measure.arrowReach)
      })
  }

  @Test("The list of private details says of each line what it is, how much of it goes, and what a press does")
  func privateList() throws {
    let found = list(.found)
    func box(_ name: String) throws -> Element {
      try #require(found.first { $0.role == "AXCheckBox" && $0.label == name }, "\(name) in \(found.map(\.label))")
    }
    #expect(found.contains { $0.words.contains("Is this private?") && $0.words.contains("2 details in 31 places") })
    // What a box of the Mac says for a dash, and VoiceOver reads as *mixed*.
    let mixed = "2"
    #expect(try box("Account numbers").value == mixed && box("Account number, 4471 0932 8").value == mixed)
    #expect(try box("Account number, BSB 000-417").value == "1" && box("Name, Nora Ellis").value == "0")
    #expect(try box("Account number, 4471 0932 8").help == "will be blacked out in part")
    #expect(try box("Name, Nora Ellis").help == "stays as it is")
    func button(_ name: String) throws -> Element {
      try #require(found.first { $0.role == "AXButton" && $0.label == name }, "\(name) in \(found.map(\.label))")
    }
    #expect(try button("Show BSB 000-417, 8 places").value == "3 of 8")
    #expect(try button("Show 4471 0932 8, 24 places").value.isEmpty)
    #expect(try button("Dates, 2 places").value == "open" && button("Amounts, 352 places").value == "closed")
    #expect(!found.contains { $0.role == "AXButton" && $0.label.hasPrefix("Names") }, "it can't be closed")
    #expect(try button("Black out 31 places").isEnabled && button("Cancel").isEnabled)
    #expect(found.contains { $0.words == "1 account number, 1 name and dates stay readable." })
    // Its box is read before the words.
    let labels = found.map(\.label)
    let first = try #require(labels.firstIndex(of: "Account number, 4471 0932 8"))
    #expect(labels[first...].dropFirst().first == "Show 4471 0932 8, 24 places")
  }

  @Test("While it reads, once the button was pressed, and when nothing was found, the list says so")
  func privateListOtherwise() throws {
    let reading = list(.reading(page: 2, count: 8, part: 0.25, soFar: [.name: 7]))
    #expect(reading.contains { $0.words.contains("Page 2 of 8. Nothing is blacked out yet.") })
    #expect(reading.contains { $0.role == "AXButton" && $0.label == "Black out" && !$0.isEnabled })
    let going = list(.found, isGoing: true)
    #expect(going.contains { $0.role == "AXButton" && $0.label == "Blacking out…" && !$0.isEnabled })
    #expect(going.contains { $0.role == "AXButton" && $0.label == "Cancel" && !$0.isEnabled })
    let nothing = list(.nothing(unread: nil))
    #expect(nothing.contains { $0.words.contains("Read the pages yourself before you send them.") })
    #expect(nothing.contains { $0.role == "AXButton" && $0.label == "Done" && $0.isEnabled })
  }
}
