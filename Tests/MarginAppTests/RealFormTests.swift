import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What went wrong on a real form of an office, the first time someone filled one in.
extension WindowTests {
  private func office(_ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "office-\(UUID().uuidString).pdf")
      try Papers.office().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: Engines.nora, signatures: [Writing.signature]))))
      defer { hand.close() }
      #expect(hand.open(file))
      try work(hand)
    }
  }

  @Test("A common word that is covered once doesn't stop the copy, and a name is still pointed out")
  func commonWords() async throws {
    try await office { hand in
      let model = hand.model
      let (first, second) = (model.packet.pages[0].id, model.packet.pages[1].id)
      hand.wait { !hand.desk.wordsAreMissing }
      model.blackOut([Cover(area: CGRect(x: 52, y: 660, width: 46, height: 14), text: "Address")], on: first)
      hand.settle(0.6)
      #expect(model.message == nil, "nobody wants to cover every Address")
      let copy = try CheckedCopy.make(of: model.packet.pages, hidden: .now(in: model.packet))
      #expect(copy.report.alsoWritten.contains { $0.page == 2 && $0.text == "Address" })
      if case .attention = model.state(of: copy) { #expect(model.waitingCount > 0, "that is no reason to look") }

      model.blackOut(
        [Cover(area: CGRect(x: 48, y: 506, width: 140, height: 20), text: "Nora Ellis, applicant")], on: first)
      #expect(hand.wait { model.message != nil })
      #expect(model.message?.title == "The same is written on page 2.")
      model.messages.endShown(.action)
      #expect(model.page(second)?.blackoutCount == 1)
    }
  }

  @Test("The same is found as whole words, however it is spaced")
  func sameWords() {
    func found(_ wanted: String, in text: String) -> [String] {
      PDFKitReader.ranges(of: wanted, in: text).map { (text as NSString).substring(with: $0) }
    }
    #expect(found("address", in: "Address/Adresse (addressed) ADDRESS") == ["Address", "ADDRESS"])
    #expect(found("5550104", in: "555-0104, 555 0104 and 15550104") == ["555-0104", "555 0104"])
    #expect(found("noraellis", in: "Nora\nEllis. Noraellison") == ["Nora\nEllis"])
    #expect(found("aa", in: "a a a").count == 1 && found("", in: "a").isEmpty && found("a", in: "").isEmpty)
    #expect(Telling.isOrdinary("Address") && Telling.isOrdinary("Date of birth") && !Telling.isOrdinary("Apt 4"))
    #expect(Telling.parts(of: "Nora Ellis, applicant").contains("Nora Ellis"))
  }

  @Test("A box that says Sign is for a signature, and a note can be dismissed")
  func boxToSign() async throws {
    try await office { hand in
      let model = hand.model
      model.choose(.fill)
      #expect(hand.wait(20) { model.allBlanks.contains { $0.blank.kind == .signature } })
      let line = try #require(model.allBlanks.first { $0.blank.kind == .signature })
      #expect(line.blank.name.hasPrefix("Sign within border"))
      model.sign(.blank(line.place))
      let mark = try #require(model.packet.pages[0].marks.first { $0.isSignature })
      #expect(line.blank.area.insetBy(dx: -1, dy: -1).contains(mark.frame), "it stays inside of the border")
      #expect(!model.linesToSign.contains(line.place))

      let other = try #require(model.allBlanks.first { $0.blank.kind == .line && !$0.blank.isOptional })
      let before = model.waitingCount
      model.ignore(other.place)
      #expect(model.waitingCount == before - 1)
    }
  }

  @Test("A date that shares its cell with something else is found, and so is the place beside it")
  func sharedCell() async throws {
    try await office { hand in
      let model = hand.model
      model.choose(.fill)
      #expect(hand.wait(20) { model.allBlanks.contains { $0.blank.date != nil } })
      let blanks = model.allBlanks.map(\.blank)
      let date = try #require(blanks.first { $0.name == "Date (YYYY-MM-DD)" })
      let city = try #require(blanks.first { $0.name == "City" })
      #expect(date.area.maxX < 218 && city.area.minX > 218 && city.area.maxX < 370 && city.detail == .city)
      #expect(TodaysDate.ways(toFill: date).first?.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil)
    }
  }

  @Test("A wide page among others is shown smaller, and the margin lies on none of them")
  func wideAmongOthers() async throws {
    try await office { hand in
      let model = hand.model
      let before = hand.desk.layout.sheets[0].frame.width
      let wide = FileManager.default.temporaryDirectory.appending(path: "wide-\(UUID().uuidString).pdf")
      try SourceFile.blank(CGSize(width: 1_400, height: 800)).contents.write(to: wide)
      defer { try? FileManager.default.removeItem(at: wide) }
      model.insert([wide], at: 1)
      #expect(hand.wait { model.packet.pages.count == 3 })
      hand.settle(0.5)
      let layout = hand.desk.layout
      #expect(layout.sheets.allSatisfy { $0.frame.maxX <= layout.marginLeft(scrolled: 0) + 0.5 })
      #expect(abs(layout.sheets[1].frame.width - before) < 1 && layout.sheets[0].frame.width == before)
      #expect(!hand.desk.isWide)
    }
  }

  @Test("A saved thing is put where someone clicks, in a blank if there is one")
  func shelf() async throws {
    try await office { hand in
      let model = hand.model
      let id = model.packet.pages[0].id
      #expect(hand.wait { model.savedThings.contains { $0.name == "Address" } })
      let address = try #require(model.savedThings.first { $0.name == "Address" })
      model.takeSaved(address.id)
      #expect(model.carried == address.id && model.message?.title == "Click where it should go.")
      hand.press(.escape)
      #expect(model.carried == nil && model.message == nil)

      // On empty paper it is a text of its own.
      model.takeSaved(address.id)
      hand.click(hand.onPage(0, 400, 200))
      #expect(model.page(id)?.marks.map { $0.note?.text } == [address.value] && model.carried == nil)

      // In a blank it is the answer, and today's date is written the way the page asks for it.
      model.choose(.fill)
      #expect(hand.wait(20) { model.allBlanks.contains { $0.blank.date != nil } })
      model.takeSaved("today")
      hand.click(hand.onPage(0, 160, 530))
      #expect(model.page(id)?.marks.compactMap(\.answer?.value).first?.hasPrefix("20") == true)
      let name = try #require(model.savedThings.first { $0.id.hasPrefix("signature") })
      let page = try #require(model.page(id))
      #expect(model.putDown(name.id, at: CGPoint(x: 280, y: 792 - 460), on: page))
      #expect(model.linesToSign.isEmpty)
    }
  }

  @Test("What is whited out can be written on")
  func whiteOut() async throws {
    try await office { hand in
      let model = hand.model
      let id = model.packet.pages[0].id
      hand.wait { !hand.desk.wordsAreMissing }
      model.choose(.blackOut)
      model.inHand.cover = .paper
      model.inHand.blackOut = .area
      hand.drag(from: hand.onPage(0, 50, 168), to: hand.onPage(0, 160, 184))
      let mark = try #require(model.page(id)?.marks.first)
      #expect(mark.isWhiteOut && mark.cover?.paper == .white && model.heldDetailCount == 0)
      model.choose(.text)
      hand.click(hand.onPage(0, 60, 178))
      hand.type("Town")
      hand.press(.escape)
      #expect(model.page(id)?.layers.map { $0.note?.text } == [nil, "Town"])
      hand.press(.escape)
      hand.command("z")
      hand.command("z")
      #expect(model.page(id)?.marks.isEmpty == true)
    }
  }
}
