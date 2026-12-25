import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// One line of strokes, which nobody takes for the other name.
@MainActor private let samsName: StoredSignature = {
  let strokes = Writing.signature.strokes
  return StoredSignature(strokes: [strokes[0], strokes[1]])
}()

/// Papers on which another reader found that somebody else's line was signed, or that one's own no longer counted. Each is
/// worked in the window, from the first line to the last look.
extension WindowTests {
  private func open(
    _ paper: Data, details: [DetailKind: String] = [:], signatures: [StoredSignature]? = nil,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      let kept = signatures ?? [Writing.signature]
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: details, signatures: kept))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "signed-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      let model = hand.model
      model.askForBlanks()
      #expect(hand.wait(20) { model.lookedThrough.isEmpty && !model.allBlanks.isEmpty })
      hand.settle(0.1)
      try work(hand)
    }
  }

  private func plain(_ text: String?) -> String { (text ?? "-").replacingOccurrences(of: "\u{a0}", with: " ") }

  private typealias Placed = (place: BlankPlace, blank: FormBlank)

  private func lines(_ model: DocumentModel) -> [Placed] { model.allBlanks.filter { $0.blank.kind == .signature } }
  private func toSign(_ model: DocumentModel) -> [Placed] {
    lines(model).filter { model.waits($0.blank, at: $0.place) }
  }
  private func dates(_ model: DocumentModel) -> [Placed] { model.allBlanks.filter { $0.blank.date != nil } }
  /// Which lines have a signature.
  private func signed(_ model: DocumentModel) -> [Int] {
    lines(model).indices.filter { !model.isEmpty(lines(model)[$0].blank, at: lines(model)[$0].place) }
  }
  private func press(_ hand: Hand) {
    hand.model.take(.sign)
    hand.model.hurry()
    hand.settle(0.05)
  }

  private func signLine(_ index: Int, _ hand: Hand) {
    hand.model.sign(.blank(lines(hand.model)[index].place))
    hand.press(.escape)
    hand.settle(0.05)
  }

  /// What the last look says about signatures.
  private func lastLook(_ hand: Hand) throws -> LookRow {
    let model = hand.model
    model.send(aim: .send)
    #expect(hand.wait(20) { if case .lastLook(.working) = model.sheet { false } else { model.sheet != nil } })
    defer { model.leaveSheet() }
    let rows: [LookRow] =
      switch model.sheet {
      case .lastLook(.ready(let rows)), .lastLook(.attention(let rows, _, _)): rows
      default: []
      }
    return try #require(rows.first { $0.label == "Signed" })
  }

  // MARK: 1. One person, several parts

  private func parts(
    _ heads: [String], _ text: [String], gap: CGFloat = 94, drop: CGFloat = 46, size: CGFloat = 10,
    label: String = "Signature"
  ) -> Data {
    printed([
      { page in
        page.write("Summer week at the lake", 54, 80, 22)
        page.write("Please read each part, and sign and date it.", 54, 112)
        for (index, head) in heads.enumerated() {
          let y = 160 + CGFloat(index) * gap
          page.write(head, 54, y, size, bold: true)
          page.write(text[index], 54, y + 16)
          page.line(54, y + drop, 260)
          page.write(label, 54, y + drop + 12, 9)
          page.line(370, y + drop, 150)
          page.write("Date", 370, y + drop + 12, 9)
        }
      }
    ])
  }
  private static let sentences = [
    "I agree that photos may be shown.", "I agree that a doctor may be called.", "I have read the rules with my child.",
  ]

  /// Signs the first line and its date, and looks whether anything still asks for the other two.
  ///
  /// - Parameter more: What the last look says of them, without a warning: nobody can tell whose they are.
  private func stillAsksForAll(_ hand: Hand, more: String) throws {
    let model = hand.model
    try #require(lines(model).count == 3)
    signLine(0, hand)
    if let day = dates(model).first {
      #expect(model.write("24 December 2026", in: day.place))
      model.endTyping()
      hand.press(.escape)
    }
    #expect(toSign(model).count == 2, "the other two lines still wait")
    #expect(model.linesToSign.isEmpty)
    #expect(model.head.title != "Ready to send" && model.goToNextWaiting())
    let row = try lastLook(hand)
    #expect(!row.needsLook && plain(row.second) == "Not signed: \(more)")
  }

  @Test("One parent signs three parts with headings in capitals")
  func oneParentHeadings() async throws {
    try await open(parts(["Photo Consent", "Medical Treatment", "House Rules"], Self.sentences)) {
      try self.stillAsksForAll($0, more: "2 more")
    }
  }

  @Test("The same with headings all in capitals, and two lines of print")
  func oneParentCapitals() async throws {
    let two = [
      "Photos of my child may be shown on the", "A doctor may be called, and I pay for it",
      "I have read the rules with my child and",
    ]
    let form = printed([
      { page in
        page.write("Summer week at the lake", 54, 80, 22)
        for (index, head) in ["PHOTO CONSENT", "MEDICAL TREATMENT", "HOUSE RULES"].enumerated() {
          let y = 160 + CGFloat(index) * 94
          page.write(head, 54, y, 10, bold: true)
          page.write(two[index], 54, y + 12)
          page.write("whenever it is needed that week.", 54, y + 23)
          page.line(54, y + 48, 260)
          page.write("Signature", 54, y + 60, 9)
          page.line(370, y + 48, 150)
          page.write("Date", 370, y + 60, 9)
        }
      }
    ])
    try await open(form) { try self.stillAsksForAll($0, more: "2 more") }
  }

  @Test("The same with only the first word of each heading in capitals")
  func oneParentSentences() async throws {
    try await open(parts(["Photo consent", "Medical treatment", "House rules"], Self.sentences)) {
      try self.stillAsksForAll($0, more: "2 more")
    }
  }

  @Test("The same with Parent signature under each line")
  func oneParentParent() async throws {
    let form = parts(
      ["Photo consent", "Medical treatment", "House rules"], Self.sentences, label: "Parent\u{2019}s signature")
    try await open(form) { try self.stillAsksForAll($0, more: "2 more for Parent") }
  }

  @Test("The same with larger headings")
  func oneParentLarger() async throws {
    try await open(
      parts(["Photo Consent", "Medical Treatment", "House Rules"], Self.sentences, size: 14)
    ) { try self.stillAsksForAll($0, more: "2 more") }
  }

  @Test("The same with a little more room")
  func oneParentRoom() async throws {
    try await open(
      parts(["Photo Consent", "Medical Treatment", "House Rules"], Self.sentences, gap: 118, drop: 70)
    ) { try self.stillAsksForAll($0, more: "2 more") }
  }

  @Test("A training record: topic, date, signature", arguments: ["First Aid", "Food Hygiene"])
  func oneParentTable(last: String) async throws {
    let record = printed([
      { page in
        page.write("Training record", 54, 80, 22)
        page.write("Employee: Nora Ellis", 54, 112)
        page.table(
          140, [54, 220, 320, 540],
          [
            ["Topic", "Date", "Signature"], ["Fire Safety", "2 March 2026", ""],
            ["Manual Handling", "3 March 2026", ""],
            [last, "4 March 2026", ""],
          ])
      }
    ])
    try await open(record) { hand in
      try self.stillAsksForAll(hand, more: "2 more")
    }
  }

  @Test("Signature for photos, Signature for trips")
  func oneParentFor() async throws {
    let form = printed([
      { page in
        page.write("Summer week at the lake", 54, 80, 22)
        page.text(110, 2)
        for (index, words) in ["Signature for photos", "Signature for trips", "Signature for swimming"].enumerated() {
          let y = 200 + CGFloat(index) * 80
          page.line(54, y, 260)
          page.write(words, 54, y + 12, 9)
          page.line(370, y, 150)
          page.write("Date", 370, y + 12, 9)
        }
      }
    ])
    try await open(form) { try self.stillAsksForAll($0, more: "2 more") }
  }

  // MARK: 2. A party that isn't on the list

  private func sides(_ parties: [String], rows: [String], initials: Bool, own: String = "initials", apart: CGFloat = 30)
    -> Data
  {
    var pages: [(Print) -> Void] = [
      { page in
        page.write("Agreement for a room", 54, 80, 22)
        page.text(120)
        guard initials else { return }
        for (index, party) in parties.enumerated() {
          let name = party.prefix(1) + party.dropFirst().lowercased()
          let y = 260 + CGFloat(index) * 40
          if own == "initials" {
            page.line(54 + CGFloat(index) * 200, 260, 120)
            page.write("\(name)\u{2019}s initials", 54 + CGFloat(index) * 200, 272, 9)
          } else {
            page.row("\(name)\u{2019}s \(own)", y, line: 170, to: 330)
          }
        }
      }
    ]
    pages.append { page in
      page.write("Signatures", 54, 80, 22)
      page.text(110, 2)
      for (index, party) in parties.enumerated() {
        let y = 170 + CGFloat(index) * (CGFloat(rows.count + 1) * apart + 10)
        page.write(party, 54, y, 10, bold: true)
        for (number, row) in rows.enumerated() { page.row(row, y + apart * CGFloat(number + 1)) }
      }
    }
    return printed(pages)
  }
  private static let four = ["Signature", "Print name", "Address", "Date"]

  /// The first party signs on the last page, and presses what is offered. Nothing of the second may be signed.
  private func onlyOneSide(_ hand: Hand, last: Int = 2) {
    let model = hand.model
    let all = lines(model)
    guard all.count >= last else {
      Issue.record("only \(all.count) lines were found")
      return
    }
    let first = all.count - last
    #expect(model.linesToSign.isEmpty, "nothing is signed all at once before somebody has signed: two sides sign")
    signLine(first, hand)
    #expect(!model.linesToSign.contains(all[first + 1].place), "the line of the other side is not offered")
    press(hand)
    #expect(!signed(model).contains(first + 1), "the line of the other side stays empty")
  }

  @Test("Landlord and lodger, four rows each", arguments: ["nothing", "signature"])
  func partiesFarApartLodger(own: String) async throws {
    let paper = sides(["LANDLORD", "LODGER"], rows: Self.four, initials: own != "nothing", own: own)
    try await open(paper) { self.onlyOneSide($0) }
  }

  @Test(
    "The same with three rows each: whoever signs second still has their own line on page 1 to do",
    arguments: ["LODGER", "BOARDER"])
  func unknownPartyThree(party: String) async throws {
    let paper = sides(
      ["LANDLORD", party], rows: ["Signature", "Print name", "Date"], initials: true, own: "signature")
    try await open(paper) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 4)
      self.signLine(3, hand)
      let own = all.firstIndex {
        $0.place.page == model.packet.pages[0].id && $0.blank.name.lowercased().contains(party.lowercased())
      }
      #expect(
        own.map { model.waits(all[$0].blank, at: all[$0].place) } == true, "the lodger's own line on page 1 still waits"
      )
    }
  }

  @Test(
    "Other pairs, of which one or neither is known",
    arguments: [
      ["OWNER", "HIRER"], ["EMPLOYER", "APPRENTICE"], ["TRAINER", "TRAINEE"], ["DEBTOR", "CREDITOR"],
      ["HYRESVÄRD", "HYRESGÄST"], ["LANDLORD", "BOARDER"], ["KEEPER", "BOARDER"],
    ])
  func unknownPartyOthers(parties: [String]) async throws {
    try await open(sides(parties, rows: Self.four, initials: false)) { self.onlyOneSide($0) }
  }

  @Test("The same with the words under the lines")
  func unknownPartyUnder() async throws {
    let form = printed([
      { page in
        page.write("Agreement for a room", 54, 80, 22)
        page.text(110, 2)
        for (index, party) in ["LANDLORD", "LODGER"].enumerated() {
          let y = 200 + CGFloat(index) * 160
          page.write(party, 54, y, 10, bold: true)
          for (number, row) in ["Signature", "Print name", "Date"].enumerated() {
            page.line(54, y + 40 * CGFloat(number + 1), 260)
            page.write(row, 54, y + 40 * CGFloat(number + 1) + 11, 8)
          }
        }
      }
    ])
    try await open(form) { self.onlyOneSide($0) }
  }

  // MARK: 3. Two of the same role, far apart

  @Test("Landlord, tenant and tenant below each other, four rows each", arguments: [30, 29])
  func samePartyTwiceTenants(apart: Int) async throws {
    let paper = sides(["LANDLORD", "TENANT", "TENANT"], rows: Self.four, initials: false, apart: CGFloat(apart))
    try await open(paper) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 3)
      #expect(model.linesToSign.isEmpty, "nothing is signed all at once before somebody has signed")
      self.signLine(1, hand)
      #expect(!model.linesToSign.contains(all[2].place), "the line of the second tenant is not offered")
      self.press(hand)
      #expect(!self.signed(model).contains(2), "the line of the second tenant stays empty")
    }
  }

  @Test("The same with three rows each")
  func samePartyTwiceThree() async throws {
    let paper = sides(["LANDLORD", "TENANT", "TENANT"], rows: ["Signature", "Print name", "Date"], initials: false)
    try await open(paper) { hand in
      let model = hand.model
      try #require(self.lines(model).count == 3)
      self.signLine(1, hand)
      self.press(hand)
      #expect(!self.signed(model).contains(2), "the line of the second tenant stays empty")
    }
  }

  @Test("A witness for each party, with name, address and occupation")
  func samePartyTwiceWitnesses() async throws {
    let deed = printed([
      { page in
        page.write("Deed of gift", 54, 80, 22)
        page.text(110, 2)
        for (index, party) in ["Donor", "Recipient"].enumerated() {
          let y = 180 + CGFloat(index) * 240
          for (number, words) in [
            "\(party)\u{2019}s signature", "Date", "Witness signature", "Witness name", "Witness address", "Occupation",
          ].enumerated() {
            page.row(words, y + 32 * CGFloat(number), line: 180)
          }
        }
      }
    ])
    try await open(deed) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 4)
      self.signLine(1, hand)
      self.press(hand)
      #expect(!self.signed(model).contains(3), "the line of the second witness stays empty")
    }
  }

  // MARK: 4. A table of signers

  @Test(
    "A sheet that everybody signs, with a column between the name and the signature",
    arguments: [
      ["Holm Parcels", "Holm Parcels", "Norwood Cranes"], ["Holm Parcels", "Holm Parcels", "Holm Parcels"],
      ["Holm Parcels Ltd", "Holm Parcels Ltd", "Norwood Cranes Ltd"],
      ["Human Resources", "Human Resources", "Front Desk"],
      ["Kitchen", "Office", "Stores"],
    ], [false, true])
  func sheetOfSignersSheet(firms: [String], isKept: Bool) async throws {
    let sheet = printed([
      { page in
        page.write("Safety briefing", 54, 80, 22)
        page.write("Everybody who was there signs here.", 54, 112)
        let rows = zip(["Nora Ellis", "Sam Reed", "Olive Penn"], firms).map { [$0, $1, ""] }
        page.table(
          140, [54, 200, 350, 540], [["Name", firms[0] == "Kitchen" ? "Team" : "Company", "Signature"]] + rows)
      }
    ])
    try await open(sheet, details: isKept ? [.name: "Nora Ellis"] : [:]) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 3)
      if isKept {
        #expect(model.linesToSign == [all[0].place], "only the line with the name in Yours is offered")
        #expect(model.headOffers.last?.title == "Sign as Nora Ellis", "and not as the company")
      } else {
        #expect(
          model.linesToSign.isEmpty, "nothing is signed all at once before somebody has signed: three people sign")
      }
      self.signLine(0, hand)
      self.press(hand)
      #expect(self.signed(model) == [0], "only the line of Nora is signed")
    }
  }

  // MARK: 5. Two companies

  enum Look: CaseIterable { case twoPages, onePage, besideEachOther }

  /// - Parameter lead: What stands right over the name of the company.
  private func companies(_ words: String, _ look: Look, lead: String) -> Data {
    func block(_ page: Print, _ firm: String, _ y: CGFloat, x: CGFloat = 54) {
      if lead == "For" {
        page.write("For \(firm)", x, y, 10, bold: true)
      } else {
        page.write(lead, x, y - 14)
        page.write(firm, x, y, 10, bold: true)
      }
      let isAlone = look != .besideEachOther
      page.line(x, y + 50, isAlone ? 260 : 220)
      page.write(words, x, y + 62, 9)
      page.line(isAlone ? 370 : x, isAlone ? y + 50 : y + 100, 150)
      page.write("Date", isAlone ? 370 : x, isAlone ? y + 62 : y + 112, 9)
    }
    let start: (Print) -> Void = { page in
      page.write("Contract of supply", 54, 80, 22)
      page.text(110)
    }
    let (one, other) = ("Holm Parcels Ltd", "Norwood Rowing Club")
    return switch look {
    case .twoPages: printed([start, { block($0, one, 200) }, { block($0, other, 200) }])
    case .onePage:
      printed([
        {
          start($0); block($0, one, 200); $0.text(300); block($0, other, 390)
        }
      ])
    case .besideEachOther:
      printed([
        {
          start($0); block($0, one, 200); block($0, other, 200, x: 330)
        }
      ])
    }
  }

  private func onlyOneCompany(_ words: String, _ look: Look, lead: String) async throws {
    try await open(companies(words, look, lead: lead)) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 2)
      #expect(model.linesToSign.isEmpty, "nothing is signed all at once before somebody has signed: two companies sign")
      self.signLine(0, hand)
      self.press(hand)
      #expect(self.signed(model) == [0], "the line of the other company stays empty")
    }
  }

  @Test(
    "For a company, and under the line who signs for it",
    arguments: [
      "Signature", "Signature and stamp", "Signature of director", "Authorised signature", "Unterschrift und Stempel",
    ],
    Look.allCases)
  func twoCompaniesFor(words: String, look: Look) async throws { try await onlyOneCompany(words, look, lead: "For") }

  @Test(
    "Signed for and on behalf of a company, and under the line who signs for it",
    arguments: ["Authorised signatory", "Director"], Look.allCases)
  func twoCompaniesBehalf(words: String, look: Look) async throws {
    try await onlyOneCompany(words, look, lead: "Signed for and on behalf of")
  }

  // MARK: Two people, and nothing at their lines but Signature and Date

  enum Agreement: CaseIterable { case besideEachOther, belowEachOther, titleInCapitals, headingOverBoth, twoPages }

  private func agreement(_ layout: Agreement) -> Data {
    func sign(_ page: Print, _ x: CGFloat, _ y: CGFloat) {
      page.line(x, y, 220)
      page.write("Signature", x, y + 12, 9)
      page.line(x, y + 40, 120)
      page.write("Date", x, y + 52, 9)
    }
    func start(_ page: Print) {
      if layout == .titleInCapitals {
        page.write("LOAN AGREEMENT", 54, 80, 14, bold: true)
      } else {
        page.write("Loan of a boat", 54, 80, 22)
      }
      page.write("Between Nora Ellis, 22 Quill Street, and Sam Reed, 4 Alder Lane.", 54, 130)
      page.text(160)
      if layout == .headingOverBoth { page.write("Signatures", 54, 340, 12, bold: true) }
      sign(page, 54, 420)
    }
    return switch layout {
    case .twoPages:
      printed([
        { start($0) },
        { page in
          page.text(100)
          sign(page, 54, 420)
        },
      ])
    case .belowEachOther:
      printed([
        { page in
          start(page)
          sign(page, 54, 540)
        }
      ])
    case .besideEachOther, .titleInCapitals, .headingOverBoth:
      printed([
        { page in
          start(page)
          sign(page, 330, 420)
        }
      ])
    }
  }

  @Test("An agreement of two people with two bare lines on a page is signed by a click", arguments: Agreement.allCases)
  func bareAgreement(layout: Agreement) async throws {
    try await open(agreement(layout)) { hand in
      let model = hand.model
      try #require(self.lines(model).count == 2)
      guard layout != .twoPages else {
        // With one on each page it looks like a form that one person signs twice. That is said in BEHAVIOUR.md.
        return #expect(model.head.next?.title == "Sign and date all 2")
      }
      #expect(model.head.next?.title == "Sign" && model.linesToSign.isEmpty && model.datesToSign.isEmpty)
      self.press(hand)
      #expect(self.signed(model).isEmpty && model.tool == .sign, "it only leads there")
      self.signLine(0, hand)
      self.press(hand)
      #expect(self.signed(model) == [0] && self.toSign(model).count == 1, "the other line is still counted")
      #expect(self.dates(model).allSatisfy { model.isEmpty($0.blank, at: $0.place) })
      let row = try self.lastLook(hand)
      #expect(!row.needsLook && self.plain(row.second) == "Not signed: 1 more")
    }
  }

  // MARK: 6. Two people at one Mac

  @Test("Nora signs, then Sam takes his own signature and signs")
  func twoAtOneMacTwo() async throws {
    let shared = printed(
      (0..<2).map { number in
        { page in
          page.write(number == 0 ? "House rules" : "Signatures", 54, 80, 22)
          page.text(110)
          for (x, name) in [(CGFloat(54), "Tenant 1"), (330, "Tenant 2")] {
            page.line(x, 300, 220)
            page.write("\(name) signature", x, 312, 9)
          }
        }
      })
    let (nora, sam) = (Writing.signature, samsName)
    try await open(shared, signatures: [nora, sam]) { hand in
      let model = hand.model
      let all = self.lines(model)
      try #require(all.count == 4)
      @MainActor func who(_ index: Int) -> String {
        guard let mark = model.signature(on: all[index].place), case .signature(let name) = mark.kind else {
          return "-"
        }
        return name.signature.strokes.count == 2 ? "Sam" : "Nora"
      }
      self.signLine(0, hand)
      model.askForSignature()
      model.useSignature(sam.id)
      hand.settle(0.05)
      self.signLine(1, hand)
      #expect(who(0) == "Nora" && who(1) == "Sam", "each has signed their own line on page 1")
      self.press(hand)
      #expect(who(2) != "Sam", "after one press Sam's signature is not on the line of Tenant 1")
      self.press(hand)
      #expect(who(2) != "Sam", "after two presses Sam's signature is not on the line of Tenant 1")
    }
  }

  // MARK: 7. A date for the office

  @Test("A date for the office below a signature with a date of its own", arguments: [65, 80, 95], [true, false])
  func forTheOffice(drop: Int, isHeaded: Bool) async throws {
    let form = printed([
      { page in
        page.write("Application for a garden", 54, 80, 22)
        page.row("Full name", 140)
        page.row("Address", 170)
        page.write("Signature of applicant", 54, 300)
        page.line(160, 302, 200)
        page.write("Date", 380, 300)
        page.line(410, 302, 130)
        if isHeaded { page.write("FOR OFFICE USE ONLY", 54, 337, 10, bold: true) }
        page.write("Date:", 54, CGFloat(300 + drop))
        page.line(90, CGFloat(302 + drop), 200)
      }
    ])
    try await open(form) { hand in
      let model = hand.model
      #expect(self.lines(model).count == 1, "one line to sign is found")
      model.write("Nora Ellis", in: model.allBlanks[0].place)
      model.write("22 Quill Street", in: model.allBlanks[1].place)
      model.endTyping()
      self.press(hand)
      let office = self.dates(model).filter { $0.blank.area.minX < 300 }
      #expect(office.allSatisfy { model.isEmpty($0.blank, at: $0.place) }, "the date of the office stays empty")
    }
  }
}
