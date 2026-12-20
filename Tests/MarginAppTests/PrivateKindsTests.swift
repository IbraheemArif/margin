import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

@Suite("What is private by its kind")
struct PrivateKindsTests {
  private static let text =
    "Call Nora Ellis on 555-010-4477 or +1 (416) 555-0199 before 14 March 2027. Write to nora.ellis@example.com. "
    + "Account 4471 0093 2258 1106, IBAN GB29 NWBK 6016 1331 9268 19, security number 219-09-9999. "
    + "The rent is $1,250.00, and 300 EUR are for heating. Room 12 has 3 windows, see page 2041."

  private func found(_ kind: PrivateKind) -> [String] {
    PrivateKinds.ranges(of: kind, in: Self.text).map { (Self.text as NSString).substring(with: $0) }.sorted()
  }

  @Test func kinds() {
    #expect(found(.email) == ["nora.ellis@example.com"])
    #expect(found(.phone).count == 2 && found(.phone).allSatisfy { $0.contains("555") }, "\(found(.phone))")
    #expect(
      found(.number) == ["219-09-9999", "4471 0093 2258 1106", "GB29 NWBK 6016 1331 9268 19"], "\(found(.number))")
    #expect(found(.amount) == ["$1,250.00", "300 EUR"], "\(found(.amount))")
    #expect(found(.date) == ["14 March 2027"], "\(found(.date))")
    #expect(found(.name).count == 1 && found(.name)[0].contains("Nora Ellis"), "\(found(.name))")
  }
}

extension WindowTests {
  @Test("Everything of one kind goes in one step, on all pages, has its note, and can come back")
  func blackOutByKind() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "kinds-\(UUID().uuidString).pdf")
      let lines = ["Write to nora.ellis@example.com today", "and to olive@example.org as well"]
      try Scans.file([lines, ["Nothing here"], [lines[1]]]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      #expect(model.hiding?.found.map(\.kind) == [.email, .email, .email])
      #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 }, "somebody looks at it first")
      model.hideWhatWasFound()
      #expect(hand.wait(20) { model.message?.title == "3 places are blacked out." })
      #expect(model.packet.pages.map(\.blackoutCount) == [2, 0, 1])
      #expect(hand.desk.margin.notes.count { $0.kind == .heldDetail } == 3)
      let copy = try Export.data(for: model.packet.pages)
      #expect(copy.range(of: Data("example".utf8)) == nil)
      model.answerMessage()
      #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
      // One that is spared stays, and a kind that isn't wanted goes all at once.
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      model.toggleHiding(at: 1)
      #expect(model.hiding?.covered.count == 2)
      model.toggleHiding(.email)
      #expect(model.hiding?.covered.isEmpty == true)
      model.toggleHiding(.email)
      #expect(model.hiding?.covered.count == 3)
      let first = try #require(model.hiding?.found.first?.place)
      let sheet = try #require(hand.desk.sheet(of: first.page))
      let middle = CGPoint(x: first.areas[0].midX, y: sheet.size.height - first.areas[0].midY)
      hand.click(hand.onPage(0, middle.x, middle.y))
      #expect(model.hiding?.covered.count == 2, "a click on the page spares one")
      hand.press(.escape)
      #expect(model.hiding == nil && model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
    }
  }
}
