import AppKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What is seen on a page, and why. Each test is a kind of paper and not one paper.
@Suite("Find private, what it sees on a page", .serialized)
struct PageReasonsTests {
  private func found(_ kind: PrivateKind, _ lines: [String]...) async throws -> [String] {
    let reader = try LinesOfText(lines)
    return try await reader.details().places(on: reader.pages.map(\.id)).filter { $0.kind == kind && $0.beginsOn }
      .map { $0.place.text.withoutLoosePunctuation }
  }

  // MARK: Labels

  @Test(
    "A label asks for what stands beside it, or under it, or in its column, and a name over a line is asked from below")
  func labels() async throws {
    #expect(try await found(.number, ["Policy\t4417 88"]) == ["4417 88"])
    #expect(try await found(.number, ["Policy number", "4417 88"]) == ["4417 88"])
    #expect(
      try await found(.number, ["Member no.\tVisits\tPaid", "4417\t12\tyes", "4419\t9\tno", "4420\t31\tyes"])
        == ["4417", "4419", "4420"])
    #expect(try await found(.name, ["Qvarn Zelbrod", "Signature of tenant"]) == ["Qvarn Zelbrod"])
  }

  @Test("A label with its answer beside it doesn't ask for the next line as well")
  func answeredLabels() async throws {
    #expect(try await found(.name, ["Tenant:\tQvarn Zelbrod", "Garden\tyes"]) == ["Qvarn Zelbrod"])
  }

  @Test("A label for something else takes a number away, and only there")
  func labelsForSomethingElse() async throws {
    #expect(try await found(.number, ["Invoice no. 20418844"]) == [])
    #expect(try await found(.number, ["Order\t20418844", "Account no.\t88442041"]) == ["88442041"])
  }

  @Test("In English a word of another language asks for nothing")
  func labelsOfOtherLanguages() async throws {
    let english = "This is a kind of note that we have for you and for all of the others in the house."
    #expect(try await found(.number, ["Lid no.\t44178", english]) == [])
    let dutch = "Dit is een brief voor u en voor het hele huis van de vereniging."
    #expect(try await found(.number, ["Lid no.\t44178", dutch]) == ["44178"])
  }

  // MARK: Capitals, and entries that are built alike

  @Test("A few capitals in an ordinary line are short for something, and in a list of capitals they are a name")
  func capitals() async throws {
    #expect(try await found(.name, ["The patient has HTN and takes BRZ for it, says the note of the clinic."]) == [])
    let list = ["PAYROLL FOR MARCH", "NAME\tPAID", "KIM ANNA\t400.00", "LEE PETER\t512.50", "ZELBROD MARIA\t380.10"]
    #expect(try await found(.name, list) == ["KIM ANNA", "LEE PETER", "ZELBROD MARIA"])
  }

  @Test("What most entries of a list are, the others are too")
  func entriesAlike() async throws {
    let list = ["Nora Ellis\tflute", "Peter Qvarn\toboe", "Grace Wood\tviola", "Maria Zelbrod\tharp"]
    #expect(try await found(.name, list) == ["Nora Ellis", "Peter Qvarn", "Grace Wood", "Maria Zelbrod"])
    #expect(try await found(.name, ["Forest Hill\t4 km", "Mill Pond\t2 km", "Old Bridge\t1 km"]) == [])
  }

  @Test("In entries that are built alike rare names are found like the others, one below the other and side by side")
  func rareNamesInLists() async throws {
    let list = [
      "Qvarn, Ozwin\tZelbrod, Sophie", "14 Alder Lane\t9 Quill Street", "555-0143\t555-0186", "",
      "Stone, Reed\tTrask, Umber", "3 Mill Road\t70 Alder Lane", "555-0109\t555-0172",
    ]
    #expect(Set(try await found(.name, list)) == ["Qvarn, Ozwin", "Zelbrod, Sophie", "Stone, Reed", "Trask, Umber"])
    let table = ["Qvarn, Ozwin\t61", "Zelbrod, Sophie\t40", "Stone, Reed\t55", "Trask, Peter\t38"]
    #expect(try await found(.name, table) == ["Qvarn, Ozwin", "Zelbrod, Sophie", "Stone, Reed", "Trask, Peter"])
  }

  @Test("In a list of names over streets one of everyday words is a name too")
  func everydayNamesInLists() async throws {
    let list = [
      "Sophie Qvarn", "14 Alder Lane", "555-0143", "", "Coral Banks", "9 Quill Street", "555-0186", "", "Peter Zelbrod",
      "3 Mill Road", "555-0109",
    ]
    #expect(try await found(.name, list) == ["Sophie Qvarn", "Coral Banks", "Peter Zelbrod"])
  }

  @Test("Towns, branches and goods that are listed the same way are nobody")
  func otherLists() async throws {
    #expect(
      try await found(.name, ["Springfield, Illinois", "Portland, Oregon", "Dover, Delaware", "Salem, Ohio"]) == [])
    let branches = [
      "Harbour Branch", "14 Alder Lane", "", "Station Branch", "9 Quill Street", "", "Market Branch", "3 Mill Road",
    ]
    #expect(try await found(.name, branches) == [])
    #expect(try await found(.name, ["Oak Shelf\t12.50", "Brass Hook\t3.20", "Pine Board\t8.75"]) == [])
  }

  @Test("A single everyday word in a column of names is no name")
  func emptyRows() async throws {
    let ward = ["BED\tPATIENT\tPLAN", "1\tQVARN, SOPHIE\tREST", "2\tEMPTY\tCLEAN", "3\tZELBROD, PETER\tREST"]
    #expect(try await found(.name, ward) == ["QVARN, SOPHIE", "ZELBROD, PETER"])
  }

  // MARK: Roles, and what stands around a name

  @Test(
    "What has an article before it is a role, there and everywhere on the page",
    arguments: [
      ["The Lender shall ask the Moulder first. Moulder may refuse.", "The Moulder\tThe Lender"],
      ["Los Vendedores entregan la finca, y la Compradora paga a los Vendedores.", "Vendedores\tLa Compradora"],
      [
        "Os Inquilinos pagam a renda, e os Inquilinos podem sair com a chave que a Senhoria deu.",
        "A Senhoria\tOs Inquilinos",
      ],
      [
        "Il Locatore concede alla Conduttrice la casa, e la Conduttrice paga il Canone.", "Il Locatore\tLa Conduttrice",
      ],
    ])
  func roles(contract: [String]) async throws { #expect(try await found(.name, contract) == []) }

  @Test("A family that begins with an article is one")
  func familiesWithArticles() async throws {
    let lines = ["Cognome: La Torre", "Abita in centro e non ha la chiave della casa."]
    #expect(try await found(.name, lines) == ["La Torre"])
  }

  @Test(
    "Titles, a second family name and the letters behind a name belong to it, and a family can be in capitals",
    arguments: [
      "Dipl.-Ing. (FH) Sophie Qvarn", "D.ª Sophie Qvarn del Prado", "Sophie Qvarn BSc MRICS", "Sophie QVARN",
      "Luca ROSSI",
      "Dr. med. Sophie Qvarn",
    ])
  func aroundNames(name: String) async throws {
    #expect(try await found(.name, [name, "14 Alder Lane, Floor 2"]) == [name])
  }

  @Test("Whoever speaks again and again before a colon is somebody")
  func speakers() async throws {
    let talk = ["Qvarn: are you there", "Zelbrod: yes", "Qvarn: good, bring the rope", "Zelbrod: all right"]
    #expect(try await found(.name, talk) == ["Qvarn", "Zelbrod", "Qvarn", "Zelbrod"])
  }

  // MARK: Numbers

  @Test("Counts, sizes, ranges and times are nobody's number")
  func counts() async throws {
    let lines = [
      "Sold 12,500 of them, and 1,84,500.00 last year.", "Open 0900-1730.", "2,400 x 1,900 x 320 mm",
      "Pages 1041-1187", "See Regulation (EU) 2016/679.",
    ]
    for kind in [PrivateKind.number, .tax, .phone] { #expect(try await found(kind, lines) == [], "\(kind)") }
  }

  @Test(
    "Phone numbers are known in many ways of writing",
    arguments: [
      "+49 30 2312 5199", "(416) 555-0199", "01632 960 417", "07700900417", "06 39 98 41 70", "(39) 95555-0136",
      "06 92345678", "503.555.0177", "(0 61 56) 99 00-17", "0 61 56 / 99 00 17", "0043/1/09 00 120",
      "+49 (0) 30 / 23125-120",
      "(+351) 299 000 120",
    ])
  func phones(number: String) async throws {
    #expect(try await found(.phone, ["Please call \(number) in the evening."]) == [number])
  }

  @Test(
    "The phone in the head of a letter is a phone, whole, and begins off",
    arguments: [
      "Tel. (0 61 56) 99 00-0", "Tel. 030/23 12 51-0", "T 020 7946 0200 F 020 7946 0201", "Tfno. 99 555 01 20",
      "Phone 0131 4960 200 (24 hrs)", "Tél. : 01.99.00.12.00", "555.010.0200 x 14",
    ])
  func letterheads(line: String) async throws {
    let reader = try LinesOfText([["Zelbrod Dental Clinic\t\t" + line, "", "", "", "Dear Ms Qvarn,"]])
    let places = try await reader.details().places(on: reader.pages.map(\.id)).filter {
      $0.kind != .name && $0.kind != .company
    }
    #expect(!places.isEmpty && places.allSatisfy { $0.kind == .phone && !$0.beginsOn }, "\(places)")
    // Every digit of it, but for what is said about it.
    let digits = places.map { $0.place.text.filter(\.isNumber) }.joined()
    #expect(line.filter(\.isNumber).hasPrefix(digits) && digits.count > 7, "\(digits)")
  }

  @Test("The phone of an office begins off, and that of somebody in the letter stays on")
  func offices() async throws {
    let letter = ["Zelbrod Dental Clinic", "01632 960 417", "", "", "", "Please call Nora Ellis on 01632 960 118."]
    #expect(try await found(.phone, letter) == ["01632 960 118"])
    #expect(
      try await found(.phone, ["Nora Ellis", "01632 960 417", "", "Work: Zelbrod Dental Clinic"]) == ["01632 960 417"])
  }

  @Test("In Germany a nought behind the dash is the exchange, and any other extension is somebody")
  func extensions() async throws {
    let line = "Rufen Sie uns an, und zwar unter (0 61 56) 99 00-0 oder bei Frau Qvarn unter (0 61 56) 99 00-17."
    #expect(try await found(.phone, [line]) == ["(0 61 56) 99 00-17"])
  }

  // MARK: Births and addresses

  @Test("A date is a birthday if a word before it says so, also a year alone")
  func births() async throws {
    let lines = [
      "Nora Ellis, b. 1874 in Speyer, moved in 1902.", "Tom Ellis, b. 4 Feb 1871.",
      "Born 9 June 1994. Signed 14 May 2026.",
    ]
    #expect(try await found(.birth, lines) == ["1874", "4 Feb 1871", "9 June 1994"])
    #expect(try await found(.name, lines) == ["Nora Ellis", "Tom Ellis"])
  }

  @Test(
    "Addresses of many countries are found whole",
    arguments: [
      ["22 Quill Street", "Hexham NE46 9ZZ"], ["Low Fold Farm, Hexham"], ["Lindenweg 14", "53999 Wendetal"],
      ["Lange Gasse 88/2/14", "1099 Quellgries"], ["12 bis rue des Lilas", "38999 Rezay"],
      ["1902 S 11th St", "Lindbrook NE 68599"],
      ["PO Box 417", "Dodge City KS 67899"],
    ])
  func addresses(lines: [String]) async throws {
    #expect(try await found(.address, lines) == [lines.joined(separator: " ")])
  }

  // MARK: The whole document

  @Test("What a label says once is found on every page, however it is written there")
  func everywhere() async throws {
    let first = ["Tenant:\tQvarn Zelbrod", "Policy number:\tPA 7731 0052"]
    let second = ["We told ZELBROD that nothing is due.", "Ref 77310052, and Q. Zelbrod signed."]
    #expect(try await found(.name, first, second) == ["Qvarn Zelbrod", "ZELBROD", "Q. Zelbrod"])
    #expect(try await found(.number, first, second) == ["PA 7731 0052", "77310052"])
  }

  @Test("Somebody whose name is a word is found by the words around it, and the flower stays")
  func everydayNames() async throws {
    let lines = ["Tenant:\tRose Field", "Dear Rose,", "the rose by the gate and the field are yours. Rose is right."]
    let names = try await found(.name, lines)
    #expect(names.prefix(2) == ["Rose Field", "Rose"] && !names.contains("rose") && !names.contains("field"))
  }

  @Test("A sheet with nothing but the lines for a machine says who it is, each part by itself")
  func machineLines() async throws {
    let reader = try LinesOfText([
      ["P<UTOZELBROD<<QVARN<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"]
    ])
    let places = try await reader.details().places(on: reader.pages.map(\.id))
    #expect(Set(places.map(\.kind)) == [.name, .tax, .birth])
    let line = try #require(try await reader.words(on: reader.pages[0]).first).area
    #expect(places.allSatisfy { $0.place.areas.allSatisfy { $0.width < line.width * 0.75 } })
  }

  @Test("Two pieces on one line are one area, and beside a large heading it doesn't reach over the line above")
  func areas() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "heading-\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: file) }
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func draw(_ text: String, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat) {
      let font = NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size)
      context.textPosition = CGPoint(x: x, y: y)
      CTLineDraw(
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), context)
    }
    // PDFKit gives every word of a line a box as high as the largest of them, which reaches over the small print above it.
    draw("we wrote to several others", 9, 72, 712)
    draw("Tenant: Qvarn Zelbrod", 9, 72, 700)
    draw("Garden", 24, 300, 700)
    context.endPDFPage()
    context.closePDF()
    let pages = Packet(try SourceFile(opening: file)).pages
    let paper = try #require(PDFDocument(url: file)?.page(at: 0))
    let said = ((paper.string ?? "") as NSString).range(of: "Qvarn")
    let asItSays = try #require(paper.selection(for: said)).bounds(for: paper)
    #expect(asItSays.maxY > 716, "the box of the word reaches over the line above")
    let word = try #require(try await PDFKitReader().words(on: pages[0]).first { $0.text == "Qvarn" })
    #expect(word.area.maxY < 711, "and whoever reads the page puts that right")
    let places = try await PrivateFinder.details(in: pages, with: PDFKitReader()).places(on: pages.map(\.id))
    let name = try #require(places.first { $0.kind == .name }?.place)
    #expect(name.areas.count == 1 && name.text == "Qvarn Zelbrod")
    // The letters stand on 700 and are 6.5 high.
    #expect(name.areas[0].minY <= 700 && name.areas[0].maxY >= 706.5 && name.areas[0].maxY < 711)
  }

  /// Everything that goes on in the next line: a name after what says it is one, an account, an address.
  @Test(
    "On a page that was scanned crooked lines go on as well, and the black lies on the words",
    arguments: [0, 0.045, -0.03])
  func crooked(lean: CGFloat) async throws {
    let reader = try LinesOfText(
      [
        [
          "4. We wrote to all of the others in the house about the new bins and the yard, and heard nothing. My son",
          "Fridolin looks after the house from January on, and he can be reached in the evening.", "",
          "5. For what is left over at the end of the year I have written down this account of yours: DE89 3704",
          "0044 0532 0130 00. Please tell me if that isn’t right any more, before the end of the month.",
        ]
      ], lean: lean)
    let details = try await reader.details()
    let places = details.flatMap(\.places)
    #expect(details.contains { $0.kind == .name && $0.text == "Fridolin" }, "\(details.map(\.text))")
    let account = try #require(details.first { $0.kind == .number })
    #expect(account.text.filter(\.isNumber) == "89370400440532013000" && account.places.first?.areas.count == 2)
    let words = try await reader.words(on: reader.pages[0])
    for area in places.flatMap(\.areas) {
      let covered = words.filter { $0.area.intersection(area).height > 5 && $0.area.intersection(area).width > 2 }
      #expect(!covered.isEmpty && covered.allSatisfy { area.insetBy(dx: -0.1, dy: -0.1).contains($0.area) })
    }
  }

  @Test("The number of a bank is found beside an account, and by itself it is nobody's")
  func banks() async throws {
    for line in [
      "Sort code 60-16-13 account 31926819", "BSB 000-417 account 1234 5678", "BLZ 370 400 44, Konto 532 013 000",
    ] {
      let details = try await LinesOfText([[line]]).details()
      #expect(details.count { $0.kind == .number } == 2, "\(line): \(details.map(\.text))")
    }
    for line in ["Our sort code is 60-16-13.", "Routing number 110000000 of the bank in the High Street"] {
      #expect(try await LinesOfText([[line]]).details().allSatisfy { $0.kind != .number }, "\(line)")
    }
  }

  @Test("Two of one family with their name written once are two people, and the word between them stays")
  func couples() async throws {
    let details = try await LinesOfText([["Rory and Oona Farrell", "12 Wattle Court, Gordon"], ["Farrell"]]).details()
    let people = details.filter { $0.kind == .name }
    #expect(Set(people.map(\.text)) == ["Rory", "Oona Farrell"], "\(people.map(\.text))")
    #expect(people.allSatisfy { $0.places.contains { $0.text == "Farrell" } }, "their name alone goes with both")
  }

  @Test("In the columns of a statement numbers are amounts, also if no currency is named")
  func amounts() async throws {
    let lines = [["Date\tAmount\tBalance", "1 Jul\t-188.87\t9051.31"]]
    #expect(try await LinesOfText(lines).details().count { $0.kind == .amount } == 2)
    #expect(try await LinesOfText([["The bridge is 188.87 long"]]).details().isEmpty)
  }
}
