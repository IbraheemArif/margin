import DeskKit
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import PrivateStore

// The person's details and signatures, and what happens to them when there is too much.

/// Without a window.
@MainActor
@Suite("Details and signatures")
struct PersonTests {
  private func store(_ files: SampleFiles) async throws -> PrivateStore {
    try await PrivateStore.open(at: files.folder.appending(path: "Private"), keys: KeyInMemory())
  }

  @Test("No more signatures are taken than can be kept, and the oldest one isn't let go of for a new one")
  func mostSignatures() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let store = try await store(files)
    let person = Person(Keeper(WorkInStore(store)))
    for _ in 0..<Person.mostSignatures {
      #expect(!person.isFull)
      #expect(person.add(Writing.signature.strokes))
    }
    try await person.save()
    let kept = person.signatures
    #expect(person.isFull && !person.add(Writing.signature.strokes))
    #expect(person.signatures == kept)
    try await person.save()
    person.delete(try #require(kept.last).id)
    #expect(!person.isFull && person.add(Writing.signature.strokes))
    try await person.save()
    let next = Person(Keeper(WorkInStore(store)))
    await next.load()
    #expect(next.signatures == person.signatures)
  }

  @Test("One detail that can't be kept doesn't keep the others and the signatures from being kept")
  func oneByOne() async throws {
    #expect(DetailField.mostLetters == StoreLimits.detailCharacters, "the field refuses what the store would")
    let files = try SampleFiles()
    defer { files.delete() }
    let store = try await store(files)
    let keeper = Keeper(WorkInStore(store))
    var said: [MarginMessage] = []
    keeper.say = { said.append($0.message) }
    keeper.unsay = { id in said.removeAll { $0.id == id } }
    let person = Person(keeper)
    let long = String(repeating: "x", count: DetailField.mostLetters + 1)
    person.set([.address: long, .name: "Nora Ellis", .city: "Port Ellery"])
    person.add(Writing.signature.strokes)
    await #expect(throws: StoreProblem.tooLarge) { try await person.save() }
    #expect(try await store.signatures().count == 1)
    #expect(Set(try await store.details().list.map(\.value)) == ["Nora Ellis", "Port Ellery"])
    #expect(said.count == 1 && said.first?.detail?.contains("Undo") == false)
    person.set([.address: "12 Alder Lane", .name: "Nora Ellis", .city: "Port Ellery"])
    try await person.save()
    #expect(try await store.details()[.street] == "12 Alder Lane" && said.isEmpty)
  }
}

extension WindowTests {
  /// Writes a name on the pad, which is open in the middle of the window, and doesn't keep it.
  @MainActor
  private func write(_ hand: Hand) {
    let size = hand.window.frame.size
    let corner = CGPoint(x: (size.width - 640) / 2, y: size.height / 2 - 192 + 97)
    for line in Writing.name() {
      hand.drag(line.map { CGPoint(x: corner.x + $0.x, y: corner.y + $0.y) }, pace: 0.014)
    }
    hand.settle(0.3)
  }

  @Test("A signature that was written and not kept isn't lost by quitting or closing without a question")
  func inkInThePad() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      hand.model.choose(.sign)
      hand.settle(0.5)
      #expect(hand.model.sheet == .signature(nil) && !hand.model.hasInk)
      self.write(hand)
      #expect(hand.model.hasInk)
      var asked: [String] = []
      Asking.answer = { saying in
        asked.append(saying.title)
        return false
      }
      #expect(!sitting.quit())
      hand.window.performClose(nil)
      hand.settle(0.3)
      #expect(asked == ["Quit without keeping your signature?", "Close it without keeping your signature?"])
      #expect(hand.window.isVisible && hand.model.sheet == .signature(nil) && hand.model.hasInk)

      // Once it is kept there is nothing left to ask.
      hand.click(CGPoint(x: (hand.window.frame.width + 640) / 2 - 76, y: hand.window.frame.height / 2 + 192 - 32))
      hand.settle(0.5)
      #expect(sitting.app.person.signatures.count == 1 && !hand.model.hasInk)
      #expect(sitting.quit() && asked.count == 2)
    }
  }

  @Test("What was written on the pad is there again after Cancel and Escape, until it is kept or cleared")
  func inkComesBack() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      let model = hand.model
      @MainActor func open() {
        model.choose(.sign)
        hand.settle(0.5)
      }
      open()
      self.write(hand)
      let ink = model.padInk
      #expect(!ink.isEmpty)
      hand.press(.escape)
      #expect(hand.wait { model.sheet == nil } && model.padInk == ink && sitting.app.person.signatures.isEmpty)
      hand.settle(0.5)
      var asked = 0
      Asking.answer = { _ in
        asked += 1
        return false
      }
      hand.window.performClose(nil)
      #expect(asked == 1 && hand.window.isVisible, "it would be gone with the window")

      open()
      #expect(hand.press("Cancel") && model.padInk == ink)
      hand.settle(0.5)
      open()
      #expect(hand.press("Clear") && !model.hasInk)
      #expect(hand.press("Cancel"))
      hand.settle(0.5)
      open()
      #expect(!model.hasInk)
      self.write(hand)
      #expect(hand.press("Keep this one"))
      #expect(hand.wait { sitting.app.person.signatures.count == 1 } && !model.hasInk)
      #expect(sitting.quit() && asked == 1)
    }
  }

  @Test("Ink on the pad of the settings is asked about as well")
  func inkInTheSettings() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      var asked = 0
      Asking.answer = { _ in
        asked += 1
        return false
      }
      let state = sitting.app.settings.state
      state.padInk = [InkStroke(points: [InkPoint(x: 1, y: 1, width: 2)])]
      #expect(!sitting.quit() && asked == 1)
      let window = sitting.app.settings.make()
      #expect(window.delegate?.windowShouldClose?(window) == false && asked == 2)
      state.close()
      #expect(!state.hasInk && window.delegate?.windowShouldClose?(window) == true)
      #expect(sitting.quit() && asked == 2)
    }
  }
}
