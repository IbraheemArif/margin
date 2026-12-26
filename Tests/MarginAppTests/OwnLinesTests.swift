import DeskKit
import FormReading
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Nobody signs for somebody else: what the margin offers, what one press signs, and what the last look says of it.
extension WindowTests {
  /// Opens a paper and waits until its lines are found.
  private func toSign(
    _ paper: Data, details: [DetailKind: String] = [:], hasSignature: Bool = true,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      let signatures = hasSignature ? [Writing.signature] : []
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: details, signatures: signatures))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "sign-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      hand.model.askForBlanks()
      #expect(hand.wait(20) { hand.model.lookedThrough.isEmpty && !hand.model.signers.waiting.isEmpty })
      try work(hand)
    }
  }

  private func plain(_ text: String?) -> String? { text?.replacingOccurrences(of: "\u{a0}", with: " ") }

  /// The role at each line that is signed, page by page.
  private func signed(_ model: DocumentModel) -> [String?] {
    model.allBlanks.filter { $0.blank.kind == .signature && !model.isEmpty($0.blank, at: $0.place) }
      .map { $0.blank.signer?.party }
  }

  @Test("In a lease the first signature says who somebody is, and one press signs and dates only the rest of theirs")
  func lease() async throws {
    try await toSign(Papers.lease()) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      #expect(lines.count == 5)
      #expect(model.head.next?.title == "Sign" && plain(model.head.detail) == "Tenant, Landlord and Witness sign here.")

      // It only leads to the lines.
      model.take(.sign)
      #expect(signed(model).isEmpty && !model.isWalking)
      #expect(model.tool == .sign && model.activeBlank == lines[0])
      #expect(ToolbarPart.hint(for: model) == "Click the line that is yours.")

      model.sign(.blank(lines[1]))
      #expect(signed(model) == ["Tenant"])
      #expect(model.head.next?.title == "Sign and date the other 2 as Tenant")
      #expect(plain(model.head.note) == "Landlord and Witness stay empty.")
      #expect(model.linesToSign == [lines[0], lines[2]] && model.datesToSign.count == 3)
      #expect(model.waitingCount == 5, "two lines, and the dates of all three")
      model.choose(.sign)
      let lit = model.packet.pages[4].id
      #expect(hand.desk.litBlanks(on: lit).map(\.blank.signer?.party) == ["Tenant"])
      #expect(ToolbarPart.hint(for: model) == "Click where your name should go.")

      model.take(.sign)
      model.hurry()
      #expect(signed(model) == ["Tenant", "Tenant", "Tenant"])
      #expect(
        model.packet.pages.map { $0.marks.compactMap(\.answer).count } == [0, 1, 0, 1, 1], "no date of the others")
      #expect(model.waitingCount == 0 && model.head.next?.id == .send && model.head.title == "Ready to send")
      #expect(model.head.detail == "Filled in and signed.")
      #expect(plain(model.head.note) == "Landlord and Witness stay empty.")
      #expect(!model.goToNextWaiting(), "Tab doesn't lead to somebody else's line")

      model.send(aim: .send)
      #expect(hand.wait(20) { if case .lastLook(.working) = model.sheet { false } else { model.sheet != nil } })
      guard case .lastLook(.ready(let rows)) = model.sheet else {
        return #expect(Bool(false), "nothing has to be looked at: \(String(describing: model.sheet))")
      }
      let row = try #require(rows.first { $0.label == "Signed" })
      #expect(plain(row.value) == "Pages 2, 4 and 5, as Tenant" && !row.needsLook)
      #expect(plain(row.second) == "Not signed: Landlord, Witness")
      #expect(rows.first { $0.label == "Blanks left" }?.value == "None")
      model.leaveSheet()

      // One step back is all that one press did, and another one everything.
      model.undo()
      #expect(signed(model) == ["Tenant"] && model.packet.pages.allSatisfy { $0.marks.allSatisfy(\.isSignature) })
      model.undo()
      #expect(signed(model).isEmpty && model.signers.waiting == lines && model.head.next?.title == "Sign")
      #expect(plain(model.head.detail) == "Tenant, Landlord and Witness sign here.")
    }
  }

  @Test("A click on somebody else's line asks who signs there, and whoever says so signs it all the same")
  func somebodyElsesLine() async throws {
    try await toSign(Papers.lease()) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      model.sign(.blank(lines[0]))
      hand.press(.escape)
      hand.desk.reveal(lines[3].page, nil, isGentle: false)
      hand.waitUntilSharp()
      let line = try #require(model.blank(at: lines[3]))
      #expect(line.signer?.party == "Landlord")
      model.choose(.sign)
      hand.click(hand.onPage(4, line.area.midX, 792 - line.area.midY))
      #expect(signed(model) == ["Tenant"], "nobody signs for the landlord by a click alone")
      #expect(hand.press("Signature, at Tenant, page 2"))
      #expect(hand.wait { model.sheet == nil })
      #expect(signed(model) == ["Tenant", "Landlord"])
      #expect(model.linesToSign == [lines[1], lines[2]] && model.signers.others.contains(lines[4]))
    }
  }

  @Test("The name in Yours that is printed at a line says it from the beginning")
  func nameInYours() async throws {
    try await toSign(Papers.lease(tenant: "Nora Ellis"), details: [.name: "Nora Ellis"]) { hand in
      let model = hand.model
      #expect(model.head.next?.title == "Sign and date all 3 as Tenant")
      #expect(signed(model).isEmpty, "it is only proposed")
      model.take(.sign)
      model.hurry()
      #expect(signed(model) == ["Tenant", "Tenant", "Tenant"] && model.waitingCount == 0)
    }
  }

  @Test("A line that nobody is named at is never signed along, and still waits after the others")
  func lineWithoutWords() async throws {
    try await toSign(Papers.lease(hasBareLine: true)) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      #expect(lines.count == 6)
      model.sign(.blank(lines[0]))
      model.take(.sign)
      model.hurry()
      #expect(signed(model) == ["Tenant", "Tenant", "Tenant"])
      #expect(model.signers.waiting == [lines[5]] && model.waitingCount == 1 && model.head.next?.title == "Sign")
      model.take(.sign)
      #expect(model.activeBlank == lines[5] && signed(model).count == 3)
    }
  }

  @Test("With one signature, and with lines that name nobody, everything is as simple as before")
  func onePartyAlone() async throws {
    try await toSign(Papers.unnamed()) { hand in
      #expect(hand.model.head.next?.title == "Sign and date all 3" && hand.model.head.note == nil)
      hand.model.sign(.blank(try #require(hand.model.signers.waiting.first)))
      #expect(hand.model.head.next?.title == "Sign and date all 2")
      hand.model.send(aim: .send)
      #expect(hand.wait(20) { if case .lastLook(.working) = hand.model.sheet { false } else { true } })
      if case .lastLook(.attention(let rows, _, _)) = hand.model.sheet {
        #expect(rows.first { $0.label == "Signed" }?.needsLook == true, "their own lines are missing")
      } else {
        #expect(Bool(false), "their own lines are missing: \(String(describing: hand.model.sheet))")
      }
      hand.model.leaveSheet()
      hand.model.take(.sign)
      hand.model.hurry()
      #expect(signed(hand.model).count == 3 && hand.model.waitingCount == 0)
    }
    try await toSign(Papers.taxForm()) { hand in
      #expect(hand.model.headOffers.last?.title == "Sign and date")
    }
  }

  @Test("A lease with three lines for tenants: one is signed, and the others are only said")
  func governmentLease() async throws {
    try await toSign(Papers.threeTenants()) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      #expect(lines.count == 5)
      model.sign(.blank(lines[2]))
      model.write("24 December 2026", in: try #require(model.fillable.first).place)
      model.endTyping()
      #expect(model.linesToSign.isEmpty && model.waitingCount == 4, "two lines and their dates")
      #expect(model.head.next?.title == "Sign" && plain(model.head.detail) == "2 more for Tenant.")
      #expect(plain(model.head.note) == "Witness and Landlord stay empty.")
      model.send(aim: .send)
      #expect(hand.wait(20) { if case .lastLook(.working) = model.sheet { false } else { model.sheet != nil } })
      guard case .lastLook(.ready(let rows)) = model.sheet else {
        return #expect(Bool(false), "nobody is held up: \(String(describing: model.sheet))")
      }
      #expect(!rows.contains { $0.needsLook })
      let row = try #require(rows.first { $0.label == "Signed" })
      #expect(plain(row.value) == "Page 1, as Tenant")
      #expect(plain(row.second) == "Not signed: Witness, Landlord, 2 more for Tenant")
    }
  }

  @Test("Patient and guardian, and two tenants side by side, are different people")
  func twoPeople() async throws {
    try await toSign(Papers.consent()) { hand in
      let model = hand.model
      model.sign(.blank(try #require(model.signers.waiting.last)))
      #expect(model.linesToSign.isEmpty && plain(model.noteOnSigners(Words.current.margin)) == "Patient stays empty.")
    }
    try await toSign(Papers.shared()) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      model.sign(.blank(lines[1]))
      #expect(model.linesToSign == [lines[3]] && model.signers.names == ["Tenant 2"])
      #expect(plain(model.head.note) == "Tenant 1 and Landlord stay empty.")
    }
    try await toSign(Papers.shared(["Tenant", "Tenant"])) { hand in
      let model = hand.model
      let lines = model.signers.waiting
      model.sign(.blank(lines[0]))
      #expect(model.linesToSign.isEmpty, "nobody can tell which of them signs where")
      #expect(model.signers.waiting == [lines[1], lines[2], lines[3]] && model.head.title == "Three left to fill")
      #expect(ToolbarPart.hint(for: model) != nil && model.head.next?.title == "Sign")
      model.choose(.sign)
      #expect(ToolbarPart.hint(for: model) == "Click the line that is yours.")
    }
  }

  @Test("Whoever has no signature yet draws it first, and is then led to the lines and not signed for")
  func drawnFirst() async throws {
    try await toSign(Papers.lease(), hasSignature: false) { hand in
      let model = hand.model
      model.take(.sign)
      #expect(model.sheet == .signature(nil))
      model.keepSignature(Writing.signature.strokes)
      #expect(model.sheet == nil && signed(model).isEmpty)
      #expect(model.tool == .sign && model.activeBlank == model.signers.waiting.first)
    }
  }
}
