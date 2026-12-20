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

  @Test("What was found is put away as soon as a page or something on it changes, however that happens")
  func hidingEndsWhenThePagesChange() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let (first, second) = (desk.pages[0].id, desk.pages[1].id)
      @MainActor func look() {
        model.beginHiding()
        #expect(desk.hand.wait(20) { model.hiding?.progress == nil })
        #expect(model.hiding?.covered.isEmpty == false)
      }
      let half = CGRect(x: 0, y: 300, width: 612, height: 492)
      let changes: [(String, @MainActor () -> Void)] = [
        ("turned", { model.turnPages([second]) }), ("undone", { model.undo() }), ("done again", { model.redo() }),
        ("cropped", { model.change { try $0.crop([first: half]) } }), ("shown whole", { model.showWhole([first]) }),
        ("marked", { model.add(.box(CGRect(x: 50, y: 50, width: 50, height: 50)), to: first) }),
        (
          "straightened",
          {
            let picture = Result { try PagePicture(reading: Scans.picture(of: ["Straight"])) }
            model.change {
              try $0.replace(second, with: picture.get(), size: CGSize(width: 792, height: 612), movingMarksBy: { $0 })
            }
          }
        ), ("held back", { model.holdBack([second]) }),
      ]
      for (name, change) in changes {
        look()
        change()
        #expect(model.hiding == nil, "\(name)")
        #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
      }
      // Where a page stands among the others says nothing about the places on it.
      look()
      model.movePages([first], to: 1)
      #expect(model.hiding != nil)
      // While it still looks for them as well.
      model.endHiding()
      model.beginHiding()
      model.turnPages([first])
      #expect(model.hiding == nil)
    }
  }

  @Test("What is found is covered with the same room as everywhere else, and what was typed as it is")
  func hidingCoversTheTails() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let typed = Mark.text("olive@example.com", at: CGPoint(x: 80, y: 120), on: desk.pages[0])
      model.add(typed, to: desk.pages[0].id)
      model.beginHiding()
      #expect(desk.hand.wait(20) { model.hiding?.progress == nil })
      let places = try #require(model.hiding).covered
      #expect(places.contains { $0.mark == typed.id } && places.contains { $0.mark == nil })
      model.hideWhatWasFound()
      for place in places {
        let marks = try #require(model.page(place.page)).marks.filter(\.isBlackout).map(\.frame)
        for area in place.areas {
          let wanted = place.mark == nil ? Cover.over(area, text: nil).area : area
          #expect(marks.contains { $0.isNear(wanted, within: 0.001) }, "\(place.text)")
        }
      }
    }
  }
}
