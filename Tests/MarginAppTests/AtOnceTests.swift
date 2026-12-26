import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What is saved for other forms, and what is done in one go.
extension WindowTests {
  @Test("What is typed is only saved when someone says so, and is offered on the next form")
  func savedForLater() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let hand = Hand(engines: .standIns())
      defer { hand.close() }
      #expect(hand.open(files.form))
      let model = hand.model
      let city = BlankPlace(page: model.packet.pages[0].id, blank: "city")
      hand.click(hand.onPage(0, 100, 208))
      hand.type("Port Ellery")
      hand.settle(0.1)
      #expect(hand.desk.margin.notes.contains { $0.id.hasSuffix("city") && $0.kind == .savable })
      #expect(model.person.details.isEmpty, "nothing is saved by itself")
      model.save(at: city)
      #expect(model.person.details == [.city: "Port Ellery"])
      hand.settle(0.1)
      #expect(!hand.desk.margin.notes.contains { $0.kind == .savable }, "it is saved already")
      let note = try #require(hand.desk.margin.notes.first { $0.id.hasSuffix("city") })
      #expect(note.kind == .kept && model.message == nil, "its note says so, and no message")

      // A second one is offered first, and the other one beside it.
      model.person.save("Harbour End", as: .city)
      model.person.save("harbour end", as: .city)
      #expect(model.person.values(for: .city) == ["Harbour End", "Port Ellery"])
      model.write("", in: city)
      let blank = try #require(model.blank(at: city))
      #expect(model.suggestions(for: blank, at: city) == ["Harbour End", "Port Ellery"])
      model.useSuggestion(at: city, "Port Ellery")
      #expect(model.answer(in: city)?.answer?.value == "Port Ellery")
      #expect(model.person.values(for: .city).first == "Port Ellery", "the one used last is the first to be offered")
    }
  }

  @Test("With as many saved as there can be, another one is refused and said, and none is lost")
  func fullDetails() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.person.set(every: [.city: (1...Person.mostOfAKind).map { "Harbour \($0)" }])
      hand.click(hand.onPage(0, 100, 208))
      hand.type("Port Ellery")
      model.save(at: try #require(model.activeBlank))
      #expect(model.message?.title == "You have kept 12 of these. Delete one to keep another.")
      #expect(model.message?.action == "Edit your details…" && model.typing != nil)
      #expect(model.person.values(for: .city).count == 12 && !model.person.isSaved("Port Ellery", as: .city))
    }
  }

  @Test("An address that was saved in several lines stands in one line where there is only one")
  func addressInLines() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let details = [DetailKind.address: "14 Alder Lane\nApartment 3", .city: "Port Ellery"]
      let hand = Hand(engines: .standIns(Keeper(WorkInMemory(details: details))))
      defer { hand.close() }
      #expect(hand.open(files.form))
      let model = hand.model
      let place = BlankPlace(page: model.packet.pages[0].id, blank: "address")
      #expect(hand.desk.margin.notes.contains { $0.kind == .suggestion("14 Alder Lane Apartment 3") })
      model.useTheRest()
      model.hurry()
      let answer = model.answer(in: place)?.answer
      #expect(answer?.value == "14 Alder Lane Apartment 3")
      model.goToBlank(place)
      #expect(model.blank(at: place).flatMap { model.savable(for: $0, at: place) } == nil, "it is saved already")
    }
  }

  @Test("The parts of a name come from the name")
  func partsOfTheName() {
    let person = Person(Keeper())
    person.set([.name: "Nora May Ellis"])
    #expect(person.values(for: .givenName) == ["Nora May"] && person.values(for: .familyName) == ["Ellis"])
    person.save("Ellis-Penn", as: .familyName)
    #expect(person.values(for: .familyName) == ["Ellis-Penn", "Ellis"])
    person.set([.city: "Port Ellery"])
    #expect(person.values(for: .cityAndPostcode).isEmpty, "half of it is no answer")
    person.set([.city: "Port Ellery", .postcode: "PE4 7LN"])
    #expect(person.values(for: .cityAndPostcode) == ["Port Ellery PE4 7LN"])
  }

  @Test("A first or last name that was saved by itself is in the settings, and can be changed and deleted there")
  func partsInTheSettings() {
    let person = Person(Keeper())
    let fields = SettingsPart.fields(of: person)
    #expect(!fields.wrappedValue.contains { $0.label == "First name" || $0.label == "Last name" })
    person.save("Nora", as: .givenName)
    person.save("Ellis", as: .familyName)
    person.save("Ellis-Penn", as: .familyName)
    #expect(
      fields.wrappedValue.prefix(5).map(\.label) == ["Your name", "First name", "Last name", "Last name 2", "Phone"])
    var new = fields.wrappedValue
    (new[1].value, new[2].value) = ("", "Ellis-Pen")
    fields.wrappedValue = new
    #expect(person.values(for: .givenName).isEmpty && person.values(for: .familyName) == ["Ellis-Pen", "Ellis"])
  }

  @Test("All the rest goes in at once while going through, and comes out with one undo")
  func fillInAll() async throws {
    try await Desk.work(.form) { desk in
      let model = desk.model
      #expect(model.headOffers.first?.title == "Go through 8 blanks")
      model.take(.fillIn)
      #expect(model.goingThrough != nil && desk.marks().isEmpty, "nothing is written before it is used")
      #expect(model.headOffers.map(\.id) == [.stop, .useTheRest] && model.head.next == nil)
      model.take(.useTheRest)
      #expect(model.isWalking && model.goingThrough == nil, "one sees each of them being written")
      #expect(desk.hand.wait(20) { !model.isWalking })
      let answers = model.packet.pages[0].marks.compactMap(\.answer?.value)
      #expect(answers.count > 2 && answers.contains("Nora Ellis"), "\(answers)")
      #expect(model.fillable.isEmpty && model.head.next?.title == "Go through 3 blanks", "what only she can answer")
      #expect(model.head.detail == "These only you can answer.")
      model.undo()
      #expect(model.packet.pages[0].marks.isEmpty)
    }
  }

  @Test("A page that is held back can be deleted from the margin, and blank pages can be added")
  func pages() async throws {
    try await Desk.report(4) { desk in
      let model = desk.model
      let ids = model.packet.pages.map(\.id)
      model.holdBack([ids[1]])
      #expect(model.heldPageCount == 1)
      model.delete(pages: [ids[1]])
      #expect(model.heldPageCount == 0 && model.packet.pages.count == 3)
      #expect(model.message == nil, "one sees that it is gone")
      model.undo()
      #expect(model.heldPageCount == 1)
      model.insertBlankPage(after: ids[0])
      #expect(model.packet.pages.count == 4 && model.currentPage == model.packet.pages[1].id)
      #expect(model.packet.pages[1].size == model.packet.pages[0].size)
      model.delete(pages: model.packet.pages.map(\.id))
      #expect(model.packet.pages.count == 4, "one page has to stay")
    }
  }

  @Test("Every line of one person is signed and dated at once")
  func signAll() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: Engines.nora, signatures: [Writing.signature]))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "three-\(UUID().uuidString).pdf")
      try Papers.unnamed().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      let model = hand.model
      model.choose(.sign)
      #expect(hand.wait(20) { model.linesToSign.count == 3 })
      #expect(model.datesToSign.count == 3)
      #expect(model.headOffers.contains { $0.title == "Sign and date all 3" })
      model.take(.sign)
      #expect(model.isWalking && model.packet.pages[0].marks.isEmpty)
      // Whoever doesn't want to wait presses anything.
      hand.press(.escape)
      #expect(!model.isWalking)
      let marks = model.packet.pages.flatMap(\.marks)
      let names = marks.count {
        if case .signature = $0.kind { true } else { false }
      }
      #expect(names == 3 && marks.count == 6)
      #expect(model.message == nil && model.linesToSign.isEmpty)
      model.undo()
      #expect(model.packet.pages.allSatisfy { $0.marks.isEmpty })
    }
  }
}
