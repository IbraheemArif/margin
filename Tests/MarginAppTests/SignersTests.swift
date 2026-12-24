import DeskKit
import FormReading
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// Whose line is whose: the words at a line, what they mean for the whole document, and the dates beside them.
@Suite struct SignersTests {
  // MARK: Words

  private func sameness(_ a: String, _ b: String, beside others: [String] = []) throws -> Blank.Sameness {
    let roles = try ([a, b] + others).map { try #require(SignerRole($0), "\($0)") }
    return roles[0].isSame(as: roles[1], counted: SignerRole.counted(among: roles))
  }

  @Test(
    "The same role is known in whatever way it is printed",
    arguments: [
      ("Tenant", "Tenant’s signature"), ("Tenant", "Signature of tenant"), ("TENANT:", "Signature of the Tenant"),
      ("Tenant 2", "Second tenant"), ("Parent/guardian", "Parent or Guardian signature"),
      ("Co-applicant", "Signature of co-applicant"), ("Unterschrift des Mieters", "Mieter"),
      ("Signature du locataire", "Le locataire"),
    ])
  func sameRoles(_ a: String, _ b: String) throws { #expect(try sameness(a, b) == .same) }

  @Test(
    "Two people are two, however alike they are called",
    arguments: [
      ("Tenant", "Landlord"), ("Tenant 1", "Tenant 2"), ("Tenant (1)", "Tenant (2)"), ("Tenant A", "Tenant B"),
      ("Applicant", "Co-applicant"), ("Applicant", "Second applicant"), ("Patient", "Parent or guardian"),
      ("Applicant", "Applicant’s parent"), ("Mieter", "Mieterin"), ("Vermieter", "Mieter"),
    ])
  func differentRoles(_ a: String, _ b: String) throws { #expect(try sameness(a, b) == .different) }

  @Test("What can be one or two people is neither")
  func unclearRoles() throws {
    #expect(try sameness("Parent", "Parent or guardian") == .unclear)
    #expect(try sameness("Tenant", "Tenant 1") == .unclear)
    #expect(try sameness("Tenant", "Tenant 2", beside: ["Tenant 1"]) == .unclear)
    #expect(try sameness("Tenant", "Tenant", beside: ["Tenant 1"]) == .unclear)
  }

  @Test("A name is the same with a second name in it, and not with another one or with Jr.")
  func names() throws {
    func sameness(_ a: String, _ b: String) throws -> Blank.Sameness {
      try #require(SignerName(a)).isSame(as: #require(SignerName(b)))
    }
    #expect(try sameness("Nora Ellis", "NORA MAY ELLIS") == .same)
    #expect(try sameness("Nora M. Ellis", "Nora May Ellis") == .same)
    #expect(try sameness("Nora May Ellis", "Nora Jane Ellis") == .different)
    #expect(try sameness("John Smith", "John Smith Jr.") == .different)
    #expect(try sameness("Nora Ellis", "Sam Ellis") == .different)
    #expect(try sameness("N. Ellis", "Nora Ellis") == .unclear)
  }

  // MARK: Papers

  private func signers(in paper: Data) async throws -> [[Blank.Signer?]] {
    let file = try SourceFile(contents: paper, from: URL(filePath: "/nowhere/Paper.pdf"))
    var pages: [[Blank.Signer?]] = []
    for page in Packet(file).pages {
      let blanks = try await FormFinder().read(page, isAsked: true).blanks
      pages.append(blanks.filter { $0.kind == .signature && !$0.isOptional }.map(\.signer))
    }
    return pages
  }

  @Test("In a lease each line has its party, from its own label or from the heading over it")
  func lease() async throws {
    let pages = try await signers(in: Papers.lease(tenant: "Nora Ellis"))
    #expect(pages.map { $0.map { $0?.role } } == [[], ["Tenant"], [], ["Tenant"], ["Tenant", "Landlord", "Witness"]])
    #expect(pages[4].map { $0?.name } == ["Nora Ellis", nil, nil])
  }

  @Test("A line without words says nothing about who signs, whatever stands over the line before it")
  func bareLine() async throws {
    let last = try await signers(in: Papers.lease(hasBareLine: true))[4]
    #expect(last.count == 4 && last.last == .some(nil), "\(last)")
  }

  @Test("Patient and parent, employer and employee, and two tenants are known")
  func others() async throws {
    #expect(try await signers(in: Papers.consent())[0].map { $0?.role } == ["Patient", "Parent or guardian"])
    let work = try await signers(in: Papers.employment())[0]
    #expect(work.map { $0?.name } == ["Olive Penn", "Nora Ellis"], "\(work)")
    #expect(work.last??.role == "Employee")
    let shared = try await signers(in: Papers.shared())
    #expect(shared.map { $0.map { $0?.role } } == [["Tenant 1", "Tenant 2"], ["Tenant 1", "Tenant 2", "Landlord"]])
    #expect(try await signers(in: Papers.unnamed()) == [[nil], [nil], [nil]])
    #expect(try await signers(in: Papers.taxForm())[0].count == 1)
  }

  // MARK: Whose is whose

  private static let pages = (0..<5).map { _ in Page.ID() }

  /// A line for each role, from the top of a page down. An empty one says nothing.
  private func line(
    _ role: String?, _ name: String? = nil, page: Int = 0, group: Int? = nil, y: CGFloat = 0, isSigned: Bool = false,
    isOptional: Bool = false
  ) -> Signers.Line {
    let isNamed = role != nil || name != nil
    let id = "\(page) \(role ?? "") \(name ?? "") \(group ?? -1) \(y)"
    return Signers.Line(
      place: BlankPlace(page: Self.pages[page], blank: id),
      signer: isNamed ? Blank.Signer(role: role, name: name, group: group ?? page) : nil,
      area: CGRect(x: 50, y: y, width: 200, height: 30), isSigned: isSigned, isOptional: isOptional)
  }

  private func signers(_ lines: [Signers.Line], names: [String] = []) -> Signers {
    Signers(lines, dates: [], names: names)
  }

  @Test("One party, or nobody at all, signs every line at once")
  func onePerson() {
    for lines in [
      [line("Tenant"), line("Tenant", page: 1), line("Tenant", page: 2)],
      [line(nil), line(nil, page: 1), line(nil, page: 2)], [line("U.S. person")],
    ] {
      let all = signers(lines)
      #expect(all.own == lines.map(\.place) && all.name == nil && all.others.isEmpty && !all.asksWhose)
    }
  }

  @Test("As long as pages are still looked through nothing is signed at once, because somebody else may turn up")
  func pagesToCome() {
    let lines = [line("Tenant"), line("Tenant", page: 1)]
    let early = Signers(lines, dates: [], names: [], isWhole: false)
    #expect(early.own.isEmpty && early.waiting == lines.map(\.place) && !early.asksWhose)
    var signed = lines + [line("Landlord", page: 1)]
    signed[0].isSigned = true
    #expect(Signers(signed, dates: [], names: [], isWhole: false).own.isEmpty)
  }

  @Test("Of several parties none is signed for until one line is, and then only the rest of that one")
  func severalParties() {
    var lines = [
      line("Tenant", page: 0), line("Tenant", page: 1), line("Tenant", page: 2), line("Landlord", page: 2),
      line("Witness", page: 2),
    ]
    let before = signers(lines)
    #expect(before.own.isEmpty && before.asksWhose && before.waiting.count == 5)
    #expect(before.everybody == ["Tenant", "Landlord", "Witness"])

    lines[1].isSigned = true
    let after = signers(lines)
    #expect(after.own == [lines[0].place, lines[2].place] && after.name == "Tenant" && after.hasBegun)
    #expect(after.waiting == after.own && after.others == [lines[3].place, lines[4].place])
    #expect(after.leavingEmpty() == ["Landlord", "Witness"])

    for index in [0, 2] { lines[index].isSigned = true }
    let done = signers(lines)
    #expect(
      done.own.isEmpty && done.waiting.isEmpty && !done.asksWhose && done.leavingEmpty() == ["Landlord", "Witness"])
  }

  @Test("A line that nobody is named at is never signed along, and still waits")
  func unknownLine() {
    var lines = [line("Tenant"), line("Tenant", page: 1), line(nil, page: 1)]
    #expect(signers(lines).own.isEmpty && signers(lines).asksWhose)
    lines[0].isSigned = true
    let after = signers(lines)
    #expect(after.own == [lines[1].place] && after.waiting == [lines[1].place, lines[2].place] && after.others.isEmpty)
    // Nor does signing it say who somebody is.
    lines[0].isSigned = false
    lines[2].isSigned = true
    #expect(signers(lines).own.isEmpty)
  }

  @Test("The place that can be read as two people's keeps all from being signed at once")
  func unclearLine() {
    var lines = [line(nil), line(nil, page: 1)]
    lines[1].signer = Blank.Signer()
    #expect(signers(lines).own.isEmpty)
  }

  @Test("The kept name says who somebody is, if it is printed at a line")
  func keptName() {
    let lines = [line("Tenant"), line("Tenant", "Nora Ellis", page: 1), line("Landlord", "Edith Whitlock", page: 1)]
    let known = signers(lines, names: ["Nora May Ellis"])
    #expect(known.own == [lines[0].place, lines[1].place] && known.name == "Tenant" && !known.hasBegun)
    #expect(known.leavingEmpty() == ["Landlord"])
    #expect(signers(lines, names: ["Sam Reed"]).own.isEmpty)
    #expect(signers(lines, names: ["Nora Ellis", "Edith Whitlock"]).own.isEmpty, "only they know which of them it is")
    // Whoever signs somebody else's line first has said who they are.
    var signed = lines
    signed[2].isSigned = true
    #expect(signers(signed, names: ["Nora Ellis"]).own.isEmpty)
  }

  @Test("Two tenants beside each other are two, whether they have numbers, names or neither")
  func twoTenants() {
    var numbered = [
      line("Tenant 1"), line("Tenant 2"), line("Tenant 1", page: 1), line("Tenant 2", page: 1),
      line("Tenant", page: 2),
    ]
    numbered[1].isSigned = true
    #expect(signers(numbered).own == [numbered[3].place])
    #expect(!signers(numbered).others.contains(numbered[4].place), "a line for a tenant can be either's")

    var named = [line("Tenant", "Nora Ellis"), line("Tenant", "Sam Reed"), line("Tenant", page: 1)]
    named[0].isSigned = true
    #expect(signers(named).own.isEmpty && signers(named).waiting == [named[2].place])
    #expect(signers(named).leavingEmpty() == ["Sam Reed"])

    var bare = [line("Tenant", y: 1), line("Tenant", y: 2), line("Landlord"), line("Tenant", page: 1)]
    #expect(signers(bare).everybody == ["Tenant", "Landlord"])
    #expect(signers(Array(bare[..<2])).everybody == ["Tenant", "another Tenant"])
    bare[0].isSigned = true
    let after = signers(bare)
    #expect(after.own.isEmpty && after.waiting == [bare[3].place])
    #expect(after.leavingEmpty() == ["another Tenant", "Landlord"])
  }

  @Test("Whoever signs for two goes on with one of them after the other")
  func twoRoles() {
    var lines = [
      line("Tenant", isSigned: true), line("Tenant", page: 1), line("Witness", isSigned: true),
      line("Witness", page: 1),
    ]
    #expect(signers(lines).own == [lines[1].place] && signers(lines).name == "Tenant")
    lines[1].isSigned = true
    #expect(signers(lines).own == [lines[3].place] && signers(lines).name == "Witness")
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
  }
}
