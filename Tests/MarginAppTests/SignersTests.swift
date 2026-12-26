import DeskKit
import FormReading
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// Whose line is whose: the words at a line, what they mean for the whole document, and the dates beside them.
@Suite struct SignersTests {
  // MARK: Words

  private func sameness(_ a: String, _ b: String) throws -> Blank.Sameness {
    try #require(SignerParty(a), "\(a)").isSame(as: #require(SignerParty(b), "\(b)"))
  }

  @Test(
    "The same party is known in whatever way it is printed",
    arguments: [
      ("Tenant", "Tenant’s signature"), ("Tenant", "Signature of tenant"), ("TENANT:", "Signature of the Tenant"),
      ("Tenant 2", "Second tenant"), ("Parent/guardian", "Parent or Guardian signature"),
      ("Co-applicant", "Signature of co-applicant"), ("Unterschrift des Mieters", "Mieter"),
      ("Signature du locataire", "Le locataire"),
    ])
  func sameParties(_ a: String, _ b: String) throws { #expect(try sameness(a, b) == .same) }

  @Test(
    "Two parties are two, however alike they are called",
    arguments: [
      ("Tenant", "Landlord"), ("Tenant 1", "Tenant 2"), ("Tenant (1)", "Tenant (2)"), ("Tenant A", "Tenant B"),
      ("Applicant", "Co-applicant"), ("Patient", "Parent or guardian"), ("Applicant", "Applicant’s parent"),
      ("Mieter", "Mieterin"), ("Vermieter", "Mieter"),
    ])
  func differentParties(_ a: String, _ b: String) throws { #expect(try sameness(a, b) == .different) }

  @Test(
    "What can be one or two people is neither",
    arguments: [
      ("Parent", "Parent or guardian"), ("Tenant", "Tenant 1"), ("Tenant", "Tenant 2"), ("Tenant", "New tenant"),
      ("Lessee or tenant", "Tenant"),
    ])
  func unclearParties(_ a: String, _ b: String) throws { #expect(try sameness(a, b) == .unclear) }

  @Test("A name is the same with a second name in it, and not with another one or with Jr.")
  func names() throws {
    func isSame(_ a: String, _ b: String) throws -> Bool {
      try #require(SignerName(whole: a)).isCertainly(#require(SignerName(whole: b)))
    }
    #expect(try isSame("Nora Ellis", "NORA MAY ELLIS") && isSame("Nora M. Ellis", "Nora May Ellis"))
    #expect(try !isSame("Nora May Ellis", "Nora Jane Ellis") && !isSame("John Smith", "John Smith Jr."))
    #expect(try !isSame("Nora Ellis", "Sam Ellis") && !isSame("N. Ellis", "Nora Ellis"))
  }

  // MARK: Whose is whose

  private static let pages = (0..<5).map { _ in Page.ID() }

  private func line(
    _ party: String?, names: [String]? = nil, page: Int = 0, y: CGFloat = 0, _ state: Signers.Line.State = .empty
  ) -> Signers.Line {
    Signers.Line(
      place: BlankPlace(page: Self.pages[page], blank: "\(page) \(party ?? "") \(names ?? []) \(y)"),
      signer: party != nil || names != nil ? Blank.Signer(party: party, names: names ?? []) : nil,
      area: CGRect(x: 50, y: y, width: 200, height: 30), state: state)
  }

  private func signers(_ lines: [Signers.Line], names: [String] = []) -> Signers {
    Signers(lines, dates: [], names: names)
  }

  @Test("One party, or nobody at all, signs every line at once")
  func onePerson() {
    for lines in [
      [line("Tenant"), line("Tenant", page: 1), line("Tenant", page: 2)],
      [line(nil), line(nil, page: 1), line(nil, page: 2)], [line(nil, names: [])],
    ] {
      let all = signers(lines)
      #expect(all.own == lines.map(\.place) && all.names.isEmpty && all.others.isEmpty && !all.asksWhose)
    }
  }

  @Test("Two bare lines on a page are never signed together, and after the first only pages with one line are")
  func bareLines() {
    var lines = [line(nil), line(nil, y: 1), line(nil, page: 1), line(nil, page: 2)]
    #expect(signers(lines).own.isEmpty && signers(lines).asksWhose && signers(lines).waiting.count == 4)
    lines[1].state = .signed
    let after = signers(lines)
    #expect(after.own == [lines[2].place, lines[3].place] && after.hasBegun && after.others.isEmpty)
    #expect(after.waiting.contains(lines[0].place), "it is still counted")
    lines.append(line(nil, page: 2, y: 1))
    #expect(signers(lines).own.isEmpty && signers(lines).waiting.count == 4)
  }

  @Test("Whoever signs for two parties has their lines on another page one by one, unless their name is at both")
  func twoPartiesOnAPage() {
    var lines = [
      line("Tenant", .signed), line("Witness", .signed), line("Tenant", page: 1), line("Witness", page: 1),
      line("Tenant", page: 2), line("Landlord", page: 2),
    ]
    #expect(signers(lines).own == [lines[4].place] && signers(lines).others == [lines[5].place])
    for index in [2, 3] { lines[index].signer?.names = ["Nora Ellis"] }
    #expect(signers(lines, names: ["Nora Ellis"]).own == [2, 3, 4].map { lines[$0].place })
  }

  @Test("Of several parties none is signed for until one line is, and then only its lines on other pages")
  func severalParties() {
    var lines = [
      line("Tenant"), line("Tenant", page: 1), line("Tenant", page: 2), line("Landlord", page: 2),
      line("Witness", page: 2),
    ]
    let before = signers(lines)
    #expect(before.own.isEmpty && before.asksWhose && before.waiting.count == 5)
    #expect(before.parties == ["Tenant", "Landlord", "Witness"])
    lines[1].state = .signed
    let after = signers(lines)
    #expect(after.own == [lines[0].place, lines[2].place] && after.names == ["Tenant"] && after.hasBegun)
    #expect(after.waiting == after.own && after.others == [lines[3].place, lines[4].place])
    #expect(after.left == Signers.Left(others: ["Landlord", "Witness"]))
    for index in [0, 2] { lines[index].state = .signed }
    let done = signers(lines)
    #expect(done.waiting.isEmpty && !done.asksWhose && done.left.others == ["Landlord", "Witness"])
  }

  @Test("A second line of the same party on a page is never signed along, and still waits")
  func twiceOnAPage() {
    var lines = [
      line("Tenant", y: 700), line("Tenant", y: 100), line("Landlord"), line("Tenant", page: 1),
      line("Tenant", page: 2), line("Tenant", page: 2, y: 9),
    ]
    #expect(signers(lines).own.isEmpty)
    lines[0].state = .signed
    let after = signers(lines)
    #expect(after.own == [lines[3].place], "only where there is one")
    #expect(after.waiting == [1, 3, 4, 5].map { lines[$0].place } && after.others == [lines[2].place])
    #expect(after.left == Signers.Left(others: ["Landlord"], more: [("Tenant", 3)]))
  }

  @Test("A page for each tenant with their name on it is for each of them")
  func pageForEach() {
    var lines = [line("Tenant", names: ["Nora Ellis"]), line("Tenant", names: ["Sam Reed"], page: 1)]
    #expect(signers(lines).own.isEmpty)
    lines[0].state = .signed
    #expect(signers(lines).own.isEmpty && signers(lines).waiting == [lines[1].place])
  }

  @Test("What only may say who signs is neither signed along nor taken for somebody else")
  func guesses() {
    var lines = [
      line("Tenant"), line("Tenant", page: 1), line(nil, page: 1), line(nil, names: ["House Rules"], page: 2),
    ]
    lines[0].state = .signed
    let after = signers(lines)
    #expect(after.own == [lines[1].place] && after.others.isEmpty)
    #expect(after.waiting == lines[1...].map(\.place) && after.left.more.map(\.count) == [2])
    var guessed = [
      line(nil, names: ["Photo Consent"]), line(nil, names: ["House Rules"]), line(nil, names: [], page: 1),
    ]
    #expect(signers(guessed).own.isEmpty && signers(guessed).parties.isEmpty)
    guessed[0].state = .signed
    #expect(signers(guessed).own.isEmpty && signers(guessed).waiting.count == 2 && signers(guessed).others.isEmpty)
  }

  @Test("The kept name is certain wherever it is printed at a line, as long as the signatures don't say otherwise")
  func keptName() {
    var lines = [
      line("Tenant"), line("Tenant", names: ["Nora Ellis"], page: 1), line("Tenant", names: ["Sam Reed"], page: 1),
      line("Landlord", names: ["Edith Whitlock"], page: 1), line(nil, names: ["Holm Parcels", "Nora Ellis"], page: 2),
    ]
    let known = signers(lines, names: ["Nora May Ellis"])
    #expect(known.own == [0, 1, 4].map { lines[$0].place } && known.names == ["Tenant"] && !known.hasBegun)
    #expect(known.others == [lines[3].place] && known.waiting.contains(lines[2].place))
    #expect(signers(lines, names: ["Olive Penn"]).own.isEmpty)
    #expect(signers(lines, names: ["Nora Ellis", "Edith Whitlock"]).own.isEmpty, "only they know which of them it is")
    lines[3].state = .signed
    #expect(signers(lines, names: ["Nora Ellis"]).own.isEmpty, "the signature in use is the landlord's")
    lines[3].state = .empty
    lines[1].state = .signedByAnother
    #expect(signers(lines, names: ["Nora Ellis"]).own.isEmpty, "Nora has signed, and this is another signature")
  }

  @Test("Lines signed with another signature are somebody else's, and so are the rest of that party's")
  func anotherSignature() {
    var lines = [line("Tenant 1"), line("Tenant 2"), line("Tenant 1", page: 1), line("Tenant 2", page: 1)]
    lines[0].state = .signedByAnother
    #expect(signers(lines).own.isEmpty && signers(lines).waiting.count == 3)
    lines[1].state = .signed
    #expect(signers(lines).own == [lines[3].place] && signers(lines).others == [lines[2].place])
    var unnamed = [line(nil), line(nil, page: 1)]
    unnamed[0].state = .signedByAnother
    #expect(signers(unnamed).own.isEmpty && signers(unnamed).waiting == [unnamed[1].place])
  }

  @Test("As long as pages are still looked through nothing is signed at once, because somebody else may turn up")
  func pagesToCome() {
    let lines = [line("Tenant"), line("Tenant", page: 1)]
    let early = Signers(lines, dates: [], names: [], isWhole: false)
    #expect(early.own.isEmpty && early.waiting == lines.map(\.place) && !early.asksWhose)
    var signed = lines + [line("Landlord", page: 1)]
    signed[0].state = .signed
    #expect(Signers(signed, dates: [], names: [], isWhole: false).own.isEmpty)
  }

  // MARK: Dates

  private func owners(_ lines: [CGRect], _ dates: [CGRect]) -> [Int?] {
    let page = Self.pages[0]
    let all = lines.enumerated().map {
      Signers.Line(place: BlankPlace(page: page, blank: "line \($0)"), area: $1)
    }
    let days = dates.enumerated().map { Signers.DateLine(place: BlankPlace(page: page, blank: "date \($0)"), area: $1) }
    let owners = Signers.owners(of: days, among: all)
    return days.map { day in owners[day.place].flatMap { owner in all.firstIndex { $0.place == owner } } }
  }

  private func area(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100) -> CGRect {
    CGRect(x: x, y: y, width: width, height: 22)
  }

  @Test("A date belongs to the line that it stands beside or right under, and to none where that isn't clear")
  func dates() {
    #expect(owners([area(50, 500), area(50, 400)], [area(300, 500), area(300, 400)]) == [0, 1], "beside")
    #expect(owners([area(50, 500), area(300, 500)], [area(50, 470), area(300, 470)]) == [0, 1], "under two columns")
    #expect(owners([area(50, 500), area(50, 440)], [area(50, 470), area(50, 410)]) == [0, 1], "under each")
    #expect(
      owners([area(50, 500), area(330, 500)], [area(180, 500), area(460, 500)]) == [0, 1], "each after its line")
    #expect(owners([area(50, 500), area(200, 500)], [area(400, 500)]) == [nil], "one date after two lines")
    #expect(owners([area(50, 470), area(50, 410)], [area(50, 500), area(50, 440)]) == [nil, nil], "over each")
    #expect(owners([area(50, 500)], [area(50, 300)]) == [nil], "far below")
    #expect(owners([area(50, 500), area(50, 380)], [area(50, 400)]) == [nil], "nearer to the next")
    #expect(owners([area(50, 500)], [area(300, 500), area(50, 440)]) == [0, nil], "a line has one date")
    #expect(owners([area(50, 500, 300)], [area(50, 470), area(200, 470)]) == [nil, nil], "two under one line")
  }
}
