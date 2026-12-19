import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp
@testable import PrivateStore

// A file that may or may not be one there is work on.

extension WindowTests {
  @MainActor
  private func question(_ hand: Hand) throws -> MarginMessage {
    hand.settle(0.2)
    return try #require(hand.model.question).message()
  }

  @Test("The same form for someone else shows nothing of the first one, and asks")
  func sameForm() async throws {
    try await Shelf.work { shelf in
      let olive = try shelf.copy(shelf.files.form, to: "For Olive.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.form)
      let box = first.drawBox()
      #expect(first.quit())

      let second = shelf.sit()
      #expect(second.hand.open(olive))
      let asked = try self.question(second.hand)
      #expect(asked.title == "You worked on a PDF just like this one today.")
      #expect(asked.action == "Carry on" && asked.otherAction == "Start fresh")
      #expect(second.hand.boxes().isEmpty && second.model.hasWork == false)
      #expect(second.bar.isEmpty, "nothing is kept yet")
      #expect(try second.documents.count == 1)

      #expect(second.hand.press("Start fresh"))
      #expect(second.model.question == nil && second.hand.boxes().isEmpty)
      let own = second.drawBox(300)
      second.waitUntilKept()
      #expect(second.quit())

      // Both are there, each on its own file, and neither is asked about again.
      let third = shelf.sit()
      third.hand.open(olive)
      #expect(third.model.question == nil && third.hand.boxes() == [own])
      let other = third.window()
      other.open(shelf.files.form)
      #expect(other.model.question == nil && other.boxes() == [box])
    }
  }

  @Test("A copy can carry on with the work on the first one")
  func carryOn() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      first.model.holdBack([first.model.packet.pages[2].id])
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.hand.settle(0.4)
      #expect(second.hand.boxes().isEmpty)
      second.hand.press(.enter)
      #expect(second.hand.wait { second.hand.boxes() == [box] }, "with the keyboard alone")
      #expect(second.model.packet.pages.count == 2 && !second.model.packet.canUndo)
      #expect(second.model.message == nil, "nothing was done in between")
      #expect(try second.documents.count == 1)
      second.hand.waitUntilSharp()
      #expect(second.waitUntilKept())
    }
  }

  @Test("What is done before the question is answered is never lost")
  func beforeAnswering() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      let own = second.drawBox(300)
      #expect(second.waitUntilKept(), "it is kept without an answer")
      #expect(second.model.question != nil && second.hand.press("Carry on"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "This is your earlier work.")
      second.waitUntilKept()
      #expect(second.quit())

      // Now there are two works on this one file, and their dates tell them apart.
      let third = shelf.sit()
      third.hand.open(copy)
      let asked = try self.question(third.hand)
      #expect(asked.title == "You worked on this PDF more than once.")
      #expect(asked.choices.count == 2 && asked.choices.allSatisfy { $0.hasPrefix("Today at ") })
      #expect(third.hand.boxes().isEmpty)
      third.model.endQuestion(.choice(1))
      #expect(third.hand.wait { !third.hand.boxes().isEmpty })
      #expect(third.hand.boxes() == [own], "the older one")
    }
  }

  @Test("Closing the question leaves everything as it is, and it is asked again")
  func putAside() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let before = try Data(contentsOf: shelf.place.folder.appending(path: "index"))
      let second = shelf.sit()
      second.hand.open(copy)
      #expect(second.hand.press("Close"))
      #expect(second.model.question == nil)
      second.hand.settle(1)
      #expect(second.quit())
      #expect(try Data(contentsOf: shelf.place.folder.appending(path: "index")) == before)
      let third = shelf.sit()
      third.hand.open(copy)
      #expect(third.model.question != nil)
    }
  }

  @Test("A PDF that has changed keeps its marks if someone asks for them")
  func changed() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      first.model.insert([shelf.files.form], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      let pages = first.model.packet.pages.map(\.id)
      first.model.holdBack([pages[1]])
      #expect(first.quit())

      // Written again by another app, with two more pages.
      try Papers.report(5).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      let asked = try self.question(second.hand)
      #expect(asked.title == "This PDF has changed since you worked on it.")
      #expect(asked.action == "Bring my marks" && asked.otherAction == "Start fresh")
      #expect(second.hand.boxes().isEmpty && second.model.packet.pages.count == 5)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "Your marks are here.")
      let packet = second.model.packet
      #expect(packet.pages.count == 5 && packet.heldBack.map(\.id) == [pages[1]])
      #expect(packet.pages.contains { $0.source?.file.pageCount == 1 }, "the added form too")
      #expect(second.waitUntilKept())
      #expect(try second.documents.count == 2, "the earlier work is as it was")
      second.hand.settle(0.3)
      #expect(second.quit())

      let third = shelf.sit()
      #expect(third.state.recents.map(\.name) == ["Report"], "but nobody needs it twice")
      third.hand.open(file)
      #expect(third.model.question == nil && third.hand.boxes() == [box])
    }
  }

  @Test("Stopped in the middle of bringing the marks, the app brings them the next time")
  func changedAndStopped() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      #expect(first.quit())
      try Papers.report(2).write(to: file)
      // The work was copied for the new version, and then the app was gone.
      try shelf.inStore { store in
        let document = try #require(try await store.documents().first)
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        let work = try await store.begin(opened, copying: document.id, as: WorkState.self)
        try await work.close()
      }
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.message == nil && second.hand.boxes() == [box])
      #expect(second.model.packet.pages.count == 2)
    }
  }

  @Test("What is done while earlier work is being opened isn’t lost either")
  func meanwhile() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.model.endQuestion(.action)
      var own: [Mark.ID] = []
      let wasDone = second.hand.wait {
        if second.hand.boxes().contains(box) { return true }
        own.append(second.drawBox(200 + CGFloat(own.count)))
        return false
      }
      #expect(wasDone && second.hand.boxes() == [box])
      second.waitUntilKept()
      #expect(second.quit())
      let third = shelf.sit()
      third.hand.open(copy)
      guard !own.isEmpty else { return }
      third.model.endQuestion(.choice(1))
      #expect(third.hand.wait { third.hand.boxes() == own })
    }
  }

  @Test("What had no place in a changed PDF is said, and its earlier work still offered")
  func changedTooMuch() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      first.model.add(
        .box(CGRect(x: 90, y: 90, width: 50, height: 50)), to: first.model.packet.pages[2].id)
      #expect(first.quit())
      try Papers.report(2).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "Some of your marks had no place.")
      #expect(second.model.packet.pages.count == 2)
      second.waitUntilKept()
      #expect(second.hand.wait { second.state.recents.count == 2 })
    }
  }

  @Test("Two windows can't carry on with the same work")
  func carryOnTwice() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      let box = sitting.drawBox()
      sitting.waitUntilKept()
      let other = sitting.window()
      other.open(copy)
      #expect(other.press("Carry on"))
      other.settle(0.4)
      #expect(other.boxes().isEmpty && other.model.question != nil, "the other window came forward")
      #expect(sitting.hand.boxes() == [box])
    }
  }
}
