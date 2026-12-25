import DeskKit
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is looked for because of what was blacked out. Both halves were reported on 19 December 2026: that blacking out
/// the same elsewhere *doesn't work correctly*, and that a common word like *Address* stopped a copy. Since then each new
/// spelling beside a name was one that slipped through, until whatever is covered was looked for piece by piece. So most
/// of these say what somebody covered, what another page says, and whether they are told.
@MainActor
struct TellingTests {
  nonisolated static let names = [
    // Every word of these is in the dictionary.
    "Frank Miller", "Will Smith", "Grace Young", "Rose Hill", "Mark Wood", "Dawn Baker", "Robin Cook", "Bill Banks",
    "Faith Turner", "Jack Carter", "Hope Church", "Bill Price", "Frank Page", "Christian Bishop", "April May",
    "Art Case",
    "Joy Field", "Penny Lane", "Chase Grant", "Summer Rains", "Iris Day", "Dale Winters", "Heather Fields",
    "Sterling Law",
    "Ivy Green", "Max Power", "Holly Berry", "Adam Driver", "Julia Child", "Michelle Branch",
    "GRACE YOUNG", "MARK WOOD", "BILL BANKS",
    // From elsewhere.
    "Nora Ellis", "Olive Hart", "Maria de la Cruz", "Vincent van Gogh", "Leonardo da Vinci", "João do Carmo",
    "Søren Kierkegaard", "Nguyễn Văn An", "Long Nguyen", "Bo Li", "Wu Li", "Kim Ji-woo", "Park Min", "Satoshi Tanaka",
    "Priya Sharma", "Anil Kumar", "Mohammed Al-Sayed", "Fatima bint Ali", "Ahmed Hassan", "Chidi Okafor",
    "Kwame Mensah",
    "Sean O’Brien", "Siobhán Murphy", "Ingrid Berg", "Lars Holm", "Bjørn Dahl", "Ewa Nowak", "Łukasz Kowalski",
    "Иван Петров", "Ελένη Παπαδοπούλου", "田中太郎", "محمد علي", "דוד כהן", "Rosa Parks", "Carlos Mendoza",
    "Aroha Ngata", "Amy Wu", "Ann Lee", "Kim Lee", "Joy Street", "Law Bill", "Rose Main", "Terry Gross",
    "Grace Anne Young",
    "Li, Bo", "Page, Mark", "WOOD, Mark", "Nora M. Ellis", "J. Smith", "Dr. Stone", "Mrs Green",
    // By themselves.
    "Grace", "Olive", "Miller", "Mark", "Nora",
  ]

  /// The first of the names, whose words are all in the dictionary, in the order that forms, letters and contracts use.
  nonisolated static var turnedRound: [String] {
    names.prefix(33).map { name in
      let words = name.split(separator: " ")
      return "\(words[1]), \(words[0])"
    }
  }

  nonisolated static let labels = [
    "Address", "Date of Birth", "Date of birth", "Social Security Number", "Bank Account", "Passport Number", "Name",
    "First Name", "Last Name", "Home Address", "Phone Number", "Email Address", "Rental Agreement", "RENTAL AGREEMENT",
    "Terms and Conditions", "TERMS AND CONDITIONS", "Monthly Rent", "Security Deposit", "Total Amount Due",
    "Invoice Number", "Bill To", "Bill Date", "Grace Period", "Grant Application", "Mark Scheme", "Emergency Contact",
    "Medical History", "MEDICAL HISTORY", "Patient Information", "Insurance Policy", "Signature of Tenant",
    "Place of Birth", "Page", "PAGE", "Street Address", "Post Code", "Postal Code", "House Rules", "Kitchen Appliances",
    "Utilities and Services", "Last Will and Testament", "Power of Attorney", "Statement of Account", "Opening Balance",
    "Case Number", "Art Department", "Employment History", "Tax Return", "Driving Licence", "Marital Status",
    "Next of Kin", "Terms of Payment", "Parking Space", "Reference Number", "CONFIDENTIAL", "PRIVATE AND CONFIDENTIAL",
    "Health Insurance Card", "Current Employer", "Job Title", "Net Income", "Repairs and Maintenance", "Notice Period",
    "For Official Use Only", "Summer Term", "Church Address", "Long Term Care", "Nursing Home",
    "the kitchen", "heating costs", "Yes", "None", "on the first of the month",
    // Words that are family names as well.
    "Card Holder", "Account Holder", "Policy Holder", "Medical Records", "Application Forms", "Gross Income", "Male",
    "Female / Male",
    "Records, Forms", "Kitchen, Garden and Garage", "Rooms", "Guest Rooms", "Two Weeks", "MALE", "HOLDER",
  ]

  /// On forms of a country with two languages.
  nonisolated static let labelsElsewhere = [
    "Address/Adresse", "Name / Nom", "Adresse", "Nom", "Prénom", "Date de naissance", "Numéro de téléphone",
    "Signature",
    "Code postal", "Montant total", "Geburtsdatum", "Vorname", "Straße", "Unterschrift", "Dirección", "Apellido",
  ]

  /// Several blanks are another cell of a table, as whoever reads the page measures it.
  private func isTold(_ covered: String, _ page: String, isTyped: Bool = false) -> Bool {
    let words = Telling.words(in: covered.replacing(/\ {4,}/, with: "\t"), isTyped: isTyped)
    return words.map(HeldText.init).contains { !$0.isShort && $0.isFound(in: page) }
  }

  // MARK: Names

  @Test("There are at least sixty of each")
  func areEnough() { #expect(Set(Self.names).count >= 60 && Set(Self.labels).count >= 60) }

  @Test("A name is a name and is found, also if each of its words is in the dictionary", arguments: names)
  func isName(_ name: String) {
    #expect(Telling.isName(name) && Telling.isName(name + ","))
    #expect(isTold(name, "Signed for \(name) in spring"), "\(Telling.words(in: name))")
  }

  @Test("With the family name first it is the same person", arguments: zip(names, turnedRound))
  func isTurnedRound(_ name: String, _ turned: String) {
    #expect(Telling.isName(turned))
    #expect(isTold(name, "Signed for \(turned) in spring") && isTold(turned, "Signed for \(name) in spring"))
  }

  @Test("A label or a heading is no name, and nobody is asked about it", arguments: labels + labelsElsewhere)
  func isLabel(_ label: String) {
    #expect(Telling.isOrdinary(label) && !Telling.isName(label), "\(Telling.words(in: label))")
  }

  @Test(
    "An initial or a second name can stand in between, and a single part is enough if no dictionary has it",
    arguments: [
      ("Grace Young", "Grace M. Young", true), ("Grace Young", "Young, Grace", true),
      ("Grace Young", "Grace Anne Young", true), ("Grace Anne Young", "Grace Young", true),
      ("Grace M. Young", "Young, Grace", true), ("Grace Young", "Grace has a young dog", false),
      ("Grace Young", "to grace young, please", true), ("Mark van der Wood", "MARK VAN DER WOOD", true),
      ("Maria de la Cruz", "de la Cruz, Maria", true), ("Will Smith", "the smith will mend it", false),
      ("Mark Wood", "the wood marks easily", false), ("Grace Young", "Young people like it", false),
      ("Grace Young", "Say grace to Young", false),
      ("Nora Ellis", "Ms Ellis has paid", true), ("Nora Ellis", "N. Ellis has paid", true),
      ("Nora Ellis", "ELLIS", true), ("Nora Ellis", "ellis84@mail.example", true), ("Nora Ellis", "Nora", true),
      ("Nora Ellis", "The trellis is new", false), ("Ellis", "The Ellises have paid", false),
    ])
  func piecesOfName(_ name: String, _ page: String, _ isTold: Bool) {
    #expect(self.isTold(name, page) == isTold, "\(Telling.words(in: name))")
  }

  /// What stands around a name when black covers more than the name.
  nonisolated static let around: [(before: String, after: String)] = [
    ("Tenant: ", ""), ("Tenant ", ""), ("Dr ", ""), ("", " MD"), ("", " Jr."), ("", ", 9 June 1994"),
    ("", ", born 9 June 1994"), ("", " / Mark Wood"), ("Mark Wood / ", ""), ("Mark Wood/", ""), ("Mark Wood & ", ""),
    ("", " + Mark Wood"), ("• ", " • Mark Wood"), ("(", ")"), ("“", "”"), ("", " (tenant)"), ("called “", "” here"),
    ("", " – tenant"), ("Tenant: Dr ", " PhD, 9 June 1994"), ("The Tenant (", ") pays"), ("the lease of ", " ends"),
    ("", " Tenant"), ("Tenant Name ", " Date of Birth"), ("", " Signature"), ("", " 555 010 4728"), ("", ", Ottawa"),
    ("", ", Senior Designer"), ("", " Harbour Road"), ("PATIENT ", " WARD SEVEN"), ("", "    Mathematics    Excellent"),
    ("Olive Hart    ", ""), ("Mathematics ", " Excellent"), ("", "’s deposit"),
  ]

  @Test("If black covers more than a name, the name is found all the same", arguments: names)
  func isFoundInMore(_ name: String) {
    // A single word that everybody uses needs company, and *Main* is on every envelope.
    guard name.contains(" "), name != "Rose Main" else { return }
    for (before, after) in Self.around {
      let text = before + name + after
      #expect(isTold(text, "Signed for \(name) in spring"), "\(text): \(Telling.words(in: text))")
    }
  }

  /// A dictionary knows most first names, and *Smith* as well.
  @Test("Every first name that the app knows is found from a sentence, and with a family name before it")
  func everyFirstName() {
    #expect(EverydayNames.given.count > 500)
    for name in EverydayNames.given.sorted() {
      let name = name.capitalized
      #expect(isTold("Smith, \(name)", "Signed for \(name) Smith in spring"))
      // *Paid by April* says when, and *Grace* is on every other bill.
      if LabelWords.either.contains(name.lowercased()) { continue }
      #expect(isTold("paid by \(name) on Monday", "It was \(name)"), "paid by \(name) on Monday")
    }
  }

  @Test(
    "A single word that everybody uses is somebody after a title, and where nothing else has a capital",
    arguments: [
      ("signed by Mr Miller today", "Miller"), ("paid by Miller on Monday", "Miller"), ("Mrs Green’s", "Mrs Green"),
      ("Dr. Stone MD", "Stone"), ("the Woods’ lease", "Woods"), ("paid by Mr Wood today", "Wood"),
      ("Nguyễn Văn An and others", "Nguyễn Văn An"),
      ("Mark Wood’s", "Mark Wood"), ("(Nora Ellis’s)", "Nora Ellis"), ("Eric M. Holder", "Eric Holder"),
      ("Weeks, Ruth", "Ruth Weeks"), ("Tenant: Terry Gross, 9 June 1994", "Terry Gross"),
      ("the lease of Maria de la Cruz ends", "MARIA DE LA CRUZ"),
    ])
  func inTheMiddle(_ text: String, _ name: String) {
    #expect(isTold(text, "Signed for \(name) in spring"), "\(Telling.words(in: text))")
  }

  @Test("A name whose letters stand far apart is one, whichever of the pages has it so")
  func wideLetters() {
    #expect(isTold("N O R A E L L I S", "Signed for Nora Ellis in spring"))
    #expect(isTold("Nora Ellis", "N O R A  E L L I S") && isTold("Grace Young", "G R A C E Y O U N G"))
    #expect(isTold("N o r a E l l i s", "Signed for Nora Ellis in spring"))
    #expect(Telling.words(in: "I N V O I C E").isEmpty && Telling.words(in: "a b c d e").isEmpty)
    #expect(!isTold("Justin", "just in case") && !isTold("Weston", "west on Main Street"))
  }

  @Test(
    "In a line without spaces a name is found inside of it",
    arguments: [("王小明", "患者王小明已签字"), ("欧阳娜娜", "患者欧阳娜娜已签字"), ("山田太郎", "申請者は山田 太郎です。"), ("김민수", "김민수는")])
  func withoutSpaces(_ name: String, _ page: String) { #expect(isTold(name, page)) }

  // MARK: Numbers, dates and addresses

  @Test(
    "A number, a date and an address are found, also if they were covered together with their label",
    arguments: [
      ("Account number 4417 1234 5678 9113", "Paid from 4417123456789113 in May"),
      ("Account 4417 1234 5678", "Paid from 4417 1234 5678 in May"),
      ("IBAN DE89 3704 0044 0532 0130 00", "Paid to DE89 3704 0044 0532 0130 00 in May"),
      ("Phone (555) 010-4728", "Call 555 010 4728 after six"),
      ("Social insurance number 046 454 286", "SIN 046-454-286"),
      ("Social security number 078-05-1120", "Deducted for 078-05-1120 in May"),
      ("Passport AB 123 456", "Checked AB 123 456 at the desk"), ("Policy no. HX 204 118 77", "HX 204 118 77 ends"),
      ("Sort code 12-34-56 Account 12345678", "Paid into 12345678"), ("SIN 046 454 286", "0 4 6 4 5 4 2 8 6"),
      ("She paid from account 4417 1234 5678 on Monday", "Paid from 4417 1234 5678 in May"),
      ("Nora Ellis 046 454 286", "Deducted for 046 454 286 in May"), ("£1,250.00", "The rent is 1250.00 a month"),
      ("4728", "PIN 4728"), ("DE89 3704 – 0044", "DE89 37040044"),
      ("Date of birth 9 June 1994", "She was born on 9 June 1994 in Ottawa"),
      ("Date of birth: 09/06/1994", "Born 09.06.1994"), ("The tenant was born on 9 June 1994", "Born June 9, 1994"),
      ("9 June 1994", "1994-06-09"), ("June 9th, 1994", "09/06/1994"), ("9. Juni 1994", "9 June 1994"),
      ("9 Jun 1994", "6/9/1994"),
      ("Email: nora.ellis@mail.example", "Write to nora.ellis@mail.example after six"),
      ("grace.young@mail.example", "Write to grace.young@mail.example after six"),
      ("rose@hill.example", "rose@hill.example"),
      ("Contact Nora Ellis, nora.ellis@mail.example", "Write to nora.ellis@mail.example after six"),
      ("See www.woodworks.example for more", "www.woodworks.example"),
      ("woodworks.example", "Look at woodworks.example/tables"),
      ("WOODWORKS.EXAMPLE", "Look at woodworks.example"),
      ("Address 12 Harbour Street", "She lives at 12 Harbour Street in spring"),
    ])
  func withItsLabel(_ covered: String, _ page: String) {
    #expect(isTold(covered, page), "\(Telling.words(in: covered))")
  }

  @Test("A town is no part of the name of its street, and a street is one thing with its number")
  func namesOfStreets() {
    #expect(Telling.words(in: "12 High Street, Leeds").map(\.text) == ["Leeds", "12 High Street"])
    #expect(Telling.words(in: "12 High Street Leeds").map(\.text) == ["Leeds", "12 High Street Leeds"])
    #expect(Telling.words(in: "48 Ridge Road, Ottawa").map(\.text) == ["48 Ridge Road", "Ottawa"])
    #expect(Telling.words(in: "2210 Bathgate Street").map(\.text).contains("2210 Bathgate Street"))
    // In a page of capitals not every word is one of the street.
    let page = Telling.words(in: "12 HIGH STREET " + Array(repeating: "LANE", count: 400).joined(separator: " "))
    #expect(page.allSatisfy { $0.others.count < 9 } && isTold("12 HIGH STREET LANE LANE", "at 12 High Street"))
  }

  @Test("A number is called with the letters that belong to it, and what is written in two cells isn't one number")
  func namesOfNumbers() {
    #expect(Telling.words(in: "Passport AB 123 456, checked").map(\.text) == ["AB 123 456"])
    #expect(Telling.words(in: "1,250.00\t1,300.00").map(\.text) == ["1,250.00", "1,300.00"])
    #expect(Telling.words(in: "SIN 046 454 286").map(\.text) == ["046 454 286"])
  }

  // MARK: Everything in one table

  /// What was covered, what is told then, and what isn't.
  nonisolated static let table: [(covered: String, told: [String], quiet: [String])] = [
    (
      "Account number 4417 1234 5678 9113",
      ["Paid from 4417 1234 5678 9113 in May", "4417123456789113", "4417-1234-5678-9113"],
      ["Account number", "The account is closed"]
    ),
    ("IBAN DE89 3704 0044 0532 0130 00", ["to DE89370400440532013000"], ["IBAN and BIC"]),
    ("Phone 020 7946 0958", ["ring 020 7946 0958", "02079460958"], ["Phone or write", "in 2020"]),
    ("Social insurance number 046 454 286", ["SIN 046454286", "046-454-286"], ["Social insurance number"]),
    ("Passport AB 123 456", ["AB123456", "AB 123 456"], ["Passport office"]),
    (
      "Date of birth 9 June 1994", ["born 9 June 1994", "June 9, 1994", "1994-06-09"],
      ["Date of birth", "19 June 1994", "in June"]
    ),
    ("Email: nora.ellis@mail.example", ["write to nora.ellis@mail.example"], ["by Email"]),
    ("Nora Ellis Olive Hart", ["Signed for Nora Ellis in spring", "Ms Hart", "Olive Hart"], ["an olive tree"]),
    ("Nora Ellis\tOttawa\tPaid", ["Nora Ellis", "Ms Ellis"], ["Paid in full"]),
    ("Grace Young\tMathematics\tExcellent", ["Grace Young", "Young, Grace"], ["young people", "Grace Period"]),
    (
      "Grace Young",
      [
        "GRACE YOUNG", "Grace M. Young", "grace.young@mail.example", "graceyoung84@mail.example", "Young, Grace M.",
        "Grace Young’s",
      ], ["a young girl", "Grace Period", "Young people", "The Young Vic", "with grace"]
    ),
    ("grace.young@mail.example", ["Write to grace.young@mail.example after six"], ["mail", "young"]),
    ("N O R A  E L L I S", ["Nora Ellis", "NORA ELLIS"], ["Nor a word"]),
    ("AB12 QDE", ["the car AB12 QDE", "AB12QDE"], ["AB", "12 people"]),
    ("Registration AB12 QDE", ["the car AB12 QDE", "AB12QDE"], ["Registration"]),
    ("SW1A 9ZZ", ["London SW1A 9ZZ"], ["9ZZ"]),
    ("14 Alder Lane, London SW1A 9ZZ", ["Alder Lane", "SW1A 9ZZ", "14 Alder Lane"], ["in the lane", "14 days"]),
    ("K1A 0B1", ["Ottawa K1A 0B1", "K1A0B1"], []),
    ("nellis_84", ["user nellis_84", "@nellis_84"], ["84 people"]),
    ("QQ 12 34 56 C", ["QQ123456C", "QQ 12 34 56 C"], []),
    ("A-7731", ["file A-7731", "A7731"], []),
    ("HX-204", ["HX-204", "HX204"], []),
    ("987", [], ["987 people"]),
    ("whitlock", ["Edith Whitlock", "whitlock"], ["white lock"]),
    ("nora ellis", ["Nora Ellis", "nora ellis"], []),
    ("signed by nora ellis", ["Nora Ellis", "nora ellis"], ["signed by the tenant"]),
    ("levothyroxine", ["takes levothyroxine", "Levothyroxine 50"], []),
    ("depression", [], ["the depression of 1929"]),
    ("Hashimoto", ["Hashimoto disease"], []),
    ("Mohammed bin Salman Al Saud", ["Mohammed", "Al Saud", "bin Salman"], ["the bin"]),
    ("José García", ["Jose Garcia", "GARCÍA, José", "Señor García"], []),
    ("Ayşe Yılmaz", ["AYŞE YILMAZ", "Ayse Yilmaz"], []),
    ("Łukasz Nowak", ["Lukasz Nowak", "NOWAK"], []),
    ("Jean-Luc Møller", ["Jean Luc Moller", "Møller", "JL Møller"], []),
    ("Kim Lee", ["Kim Lee", "LEE KIM", "Lee, Kim", "K. Lee"], ["the lee side"]),
    ("Kim", ["Kim called", "KIM"], ["skim milk"]),
    ("Ng", ["Ms Ng"], ["5 ng/mL"]),
    ("Mei-Ling Ng", ["Mei-Ling", "NG, MEI-LING", "Ms Ng"], ["5 ng/mL", "NG tube"]),
    ("the Smiths’ lease", ["Mr Smith", "the Smiths"], ["the lease"]),
    ("the Woods’ flat", ["Mr Woods"], ["made of wood", "the flat"]),
    ("Mr Waters’ lease", ["Mr Waters"], ["Water and heating are included", "the waters"]),
    ("Ms Banks’ account", ["Ms Banks"], ["The bank keeps the original", "Bank account"]),
    ("O'Brien", ["OBrien", "O’Brien", "AOIFE O'BRIEN"], ["brie"]),
    ("Page", [], ["Page 2 of 4", "page"]),
    ("Dr Page", ["Dr Page", "Ms Page"], ["Page 2 of 4"]),
    ("Bill Page", ["Bill Page", "Page, Bill"], ["Bill number 4", "Page 2", "Bill to"]),
    ("April Summers", ["April Summers", "Summers, April"], ["in April", "Summers are warm"]),
    (
      "Tenant: Grace Young, born 9.6.1994, SIN 046 454 286, 14 Alder Lane",
      ["Grace Young", "9.6.1994", "09/06/1994", "046454286", "Alder Lane"], ["Tenant", "14 days", "Lane"]
    ),
    ("Harbour Lawn Care", ["Harbour Lawn Care"], ["the harbour", "lawn care", "Care"]),
    ("山田太郎", ["山田太郎様"], []),
    ("Müller", ["MÜLLER", "Muller"], ["muller"]),
    ("Weiß", ["WEISS", "Weiss"], []),
    ("$48,250.00", ["48,250.00"], ["48 people"]),
    ("48 Ridge Road, Apt 4B", ["48 Ridge Road", "Ridge Road"], ["the ridge", "Apt 4B", "48 people"]),
    ("www.noraellis.example", ["see www.noraellis.example"], ["www"]),
    ("Room 12", ["Room 12"], ["12 rooms", "Room 120", "Bathroom 12"]),
    ("Total $20.00", ["Total 20.00"], ["Total", "20.00"]),
    ("McDonald", ["MCDONALD", "Mr McDonald"], []),
    ("de la Cruz", ["Abigail de la Cruz", "DE LA CRUZ"], ["de la"]),
    ("Abigail de la Cruz", ["Ms de la Cruz", "Abigail"], ["de la"]),
    ("Eller-\nmann", ["Ellermann"], []),
    ("555 010 4728 Nora", ["5550104728", "Nora Ellis"], []),
    ("CLIA 99D9999999", ["99D9999999"], []),
    // From other countries, and passwords.
    ("Sra. Lucía Fernández de Castro", ["Sra. Fernández", "Lucía"], ["Sra. Ruiz"]),
    ("Attn: K. O'Neill-Byrne", ["Ms O’Neill"], ["Attn: the office"]),
    ("Don Miguel Ruiz", ["Don Miguel", "Sr. Ruiz"], ["Don Pedro"]),
    ("Sig.ra Bianca Costa", ["Sig.ra Bianca", "Sig. Costa"], ["Sig.ra Rossi"]),
    ("D.ª Carmen Ruiz", ["Carmen Ruiz"], ["D.ª Ana"]),
    ("z. Hd. Frau Weber", ["Herr Weber"], ["z. Hd. Herrn Maier"]), ("c/o Ruth Adeyo", ["Ms Adeyo"], ["c/o the bank"]),
    ("à l’attention de Mme Petit", ["Mme Petit"], ["à l’attention de", "petit"]),
    ("Ms. Winter", ["Winter, Ms."], ["in winter"]),
    ("Wi-Fi password: tulip-Rain-77", ["tulip-Rain-77", "tuliprain77"], ["Wi-Fi", "77 people"]),
    ("moved in mid-2026", [], ["since mid-2026"]),
    // Beside them.
    ("SIN 046 454 286; 14", ["046454286"], ["14"]), ("1,250.00 (2026)", ["1,250.00"], ["in 2026"]),
    ("2nd floor, 10am", [], ["2nd floor", "at 10am"]), ("Form W-9", ["Form W-9"], ["W-9"]),
    ("a 24-hour notice", [], ["24-hour service"]), ("14 days", ["within 14 days"], ["14 rooms", "114 days"]),
    ("3 March", ["on 3 March"], ["in March", "3 April"]),
    ("Room 12, Page 2", [], ["Page 2", "Room 12"]), ("Lindenallee 9", ["Lindenallee 9", "Lindenallee"], ["9 rooms"]),
    ("b. Provide a list of all rooms", [], ["Provide a key"]), ("It is over. Timber is dear", [], ["Timber and stone"]),
    ("Condition of Dwelling Unit", [], ["The Dwelling is clean"]), ("the IRS sends it", [], ["the IRS"]),
    ("ceived the overtime", [], ["ceived a letter"]),
    ("Der Mieter zahlt für die Wohnung", [], ["zahlt für die Wohnung", "Wohnung"]),
    ("Miete von Frau Weber für Mai", ["Herr Weber", "Weber"], ["Miete für Juni"]),
    ("signé par Boulanger hier", ["M. Boulanger"], ["signé hier"]),
    // As it stands, because no piece of it says anything by itself.
    (
      "12 High Street", ["lives at 12 High Street now", "12 HIGH STREET", "(12 High Street/Leeds)"],
      ["High Street", "112 High Street", "12 Highfield"]
    ),
    ("Nora Ellis, 12 High Street", ["at 12 High Street", "Ms Ellis"], ["High Street"]),
    ("Property: 22 Church Street", ["go to 22 Church Street in Leeds"], ["Property", "Church Street"]),
    ("12 rue de l’Église", ["au 12 rue de l’Église"], ["rue de l’Église"]),
    ("9 de junio de 1984", ["nacida el 9 de junio de 1984"], ["en junio", "19 de junio de 1984"]),
    ("9th of June 1994", ["born on the 9th of June 1994"], ["in June"]), ("3/4/85", ["born 3/4/85"], ["13/4/85"]),
    ("£950 a month", ["the rent of £950 a month"], ["950 people", "a month"]), ("950", [], ["950 people"]),
    ("Rent: 850 Euro", ["Die Miete von 850 Euro"], ["Rent", "1850 Euro"]), ("ABC 123", ["the car ABC 123"], ["ABC"]),
    ("Name\t12 High Street", ["at 12 High Street"], ["Name"]),
    (
      "Diagnosis: Type 2 diabetes, HIV positive", ["She is HIV positive", "has type 2 diabetes"],
      ["Type 2", "Diagnosis", "positive"]
    ),
    ("breast cancer", ["treated for breast cancer"], ["cancer", "breast"]),
    ("hepatitis B", ["treated for hepatitis B"], ["hepatitis", "Plan B"]),

    ("dismissed for theft", ["was dismissed for theft"], ["dismissed", "theft"]),
    ("Every tenant keeps the key", ["Every tenant keeps the key"], ["the key", "Every tenant"]),
    ("Please Print Clearly", ["please print clearly"], ["Please Print"]),
    ("in writing", [], ["in writing"]), ("Mr. and Mrs.", [], ["Mr. and Mrs. Ortiz"]),
    // Two numbers beside or under each other are two.
    (
      "Visa 4417 1234 5678 9113 04/28", ["with 4417 1234 5678 9113", "4417123456789113", "4417 1234 5678 9113 05/29"],
      ["4417 1234", "in 04/28"]
    ),
    ("London W1K 9ZZ 020 7946 0958", ["Call 020 7946 0958"], ["Call 020 7946 0332", "Call 7946 0332"]),
    ("020 7946 0958 07700 900111", ["020 7946 0958", "07700 900111"], ["020 7946 0332"]),
    ("Flat 3 555 010 4728", ["5550104728"], ["555 010 4729"]),
    ("60-16-13 3192 6819", ["account 3192 6819"], ["60-16-14"]),
    ("2. 046 454 286", ["SIN 046 454 286"], ["2. Rent"]), ("BSB 000 417 1234 5678", ["account 1234 5678"], ["000 418"]),
    ("046 454 286\n123 456 782", ["SIN 046 454 286", "123456782"], ["286 123"]),
    ("980.00\n450.00\n75.50", ["Paid 980.00", "450.00"], ["in 1980"]),
    ("4417 1234 5678 9113\n4417 9999 5678 9114", ["from 4417 9999 5678 9114"], ["4417 9999 1111 2222"]),
    ("SW1A 9ZZ\nEC1A 9ZY", ["at SW1A 9ZZ", "EC1A 9ZY"], ["SW1A 9ZY"]),
    ("555-0104 555-0163", ["Call 555-0104", "555-0163"], ["555-0199"]),
    (
      "DE89 3704 0044 0532 0130 00", ["DE89 3704 0044 0532 0130 00"], ["DE21 3704 0044 0999 1234 00", "BLZ 370 400 44"]
    ),
    // A label can say that a word is a name.
    ("Last name: Hill", ["Ms Hill", "signed by Hill"], ["Last name", "up the hill"]),
    ("SURNAME YOUNG", ["Dear Ms Young"], ["young people"]), ("Nachname: Koch", ["Herr Koch"], ["der koch"]),
    ("Nom : Petit", ["Mme Petit"], ["un petit"]), ("Surname: Green", ["Ms Green"], ["Green Lane", "the green"]),
    ("Surname\tHill", ["Ms Hill", "signed by Hill"], ["Surname"]), ("Surname: Page", ["Mr Page"], ["Page 2 of 4"]),
    (
      "First name: Grace\tLast name: Hill", ["Grace Hill has paid", "Hill, Grace", "Ms Hill"],
      ["Grace Period", "Hill Street", "First name"]
    ),
    ("First name\tGrace\tLast name\tYoung", ["Grace Young"], ["Young savers", "Grace Period"]),
    ("Surname: Young\nFirst name: Grace", ["Grace M. Young"], ["Young savers"]),
    ("Last name Miller First name Grace", ["Grace Miller"], ["Grace Period"]),
    ("Name: Hill\nName: Wood", ["signed by Hill", "signed by Wood"], ["made of wood"]),
    // A whole sentence names nobody, and a family can be called like a label or a small word.
    (
      "Das Kind wohnt bei der Mutter und sieht den Vater selten.", [],
      [
        "Das Amt zahlt die Fahrt.", "Die Mutter bringt es mit.", "Das Kind muss nicht dabei sein.",
        "Der Vater holt sie ab.",
      ]
    ),
    ("Ihre Leistung war in letzter Zeit nicht gut", [], ["Ihre Papiere erhalten Sie", "In dieser Zeit", "Unser Büro"]),
    ("Sehr geehrte Damen und Herren", [], ["Sehr gut", "Damen und Herren"]),
    (
      "The Tenant has kept a dog in the Dwelling and did not pay in Good Time.", [],
      ["The Dwelling has two rooms", "in Good Repair", "Time is of the essence"]
    ),
    ("The Employee was warned twice in Writing.", [], ["Notices are given in Writing"]),
    ("Bill Gross", ["Signed for Bill Gross in spring", "Gross, Bill"], ["Gross 20.00", "Bill to"]),
    ("Priya Parent", ["for Priya Parent", "Parent, Priya", "Ms Parent"], ["Parent or guardian"]),
    ("Linh Do", ["for Linh Do", "Do, Linh"], ["Do not enter"]),
    ("Priya Das", ["for Priya Das"], ["Das Amt zahlt die Fahrt."]),
    // An initial or a title without a space.
    ("Signed: N.Ellis", ["Ms Ellis has paid", "Nora Ellis"], ["Signed"]), ("Dr.Ellis", ["Nora Ellis"], ["Dr. Hart"]),
    // A house number with its street, whatever else is covered with it.
    (
      "12 Main Street, Springfield, IL 62704", ["Write to 12 Main Street or call", "IL 62704", "in Springfield"],
      ["the main street", "Main Street", "112 Main Street"]
    ),
    ("12 High Street, Leeds LS1 9YZ", ["to 12 High Street in", "LS1 9YZ"], ["the high street", "High Street"]),
    ("12 High Street Leeds LS1 9YZ", ["to 12 High Street in", "12 High Street Leeds"], ["High Street"]),
    ("Address: 12 Main Street, Springfield", ["at 12 Main Street"], ["Address"]),
    ("lives at 12 Main Street in Springfield", ["at 12 Main Street"], ["Main Street"]),
    ("Unit 7, 2210 Bathgate Street, Toronto", ["2210 Bathgate Street", "Bathgate Street"], ["Unit 7"]),
    ("100 Main St, Dayton", ["at 100 Main St."], ["Main St."]),
    ("Flat 2, 9 Queens Road", ["9 Queens Road"], ["the queens"]),
    // A street whose name is a number.
    ("12 2nd Street, Leeds", ["at 12 2nd Street", "in Leeds"], ["2nd Street", "112 2nd Street", "12 rooms"]),
    ("12 3rd Avenue, Springfield, IL 62704", ["at 12 3rd Avenue"], ["on 3rd Avenue", "the 3rd"]),
    ("12 East 5th Street, Leeds", ["at 12 East 5th Street"], ["5th Street", "East 5th Street"]),
    ("Nora Ellis 12 2nd Street", ["at 12 2nd Street", "Ms Ellis"], ["2nd Street"]),
    ("12 2e Avenue, Québec", ["au 12 2e Avenue"], ["la 2e Avenue"]),
    ("1e Helmersstraat 45, Amsterdam", ["op 1e Helmersstraat 45", "Helmersstraat 45"], ["45 kamers"]),
    ("Nora Ellis, Room 12, 2nd Floor", ["Ms Ellis"], ["Room 12", "on the 2nd Floor"]),
    ("Nora Ellis, May 2nd 12 rooms", ["Ms Ellis"], ["on May 2nd", "12 rooms"]),
    ("Hauptstraße 12, 10000 Berlin", ["wohnt Hauptstraße 12 in"], ["Hauptstraße 120", "an der Hauptstraße"]),
    ("Kerkstraat 9\n3511 AB Utrecht", ["adres is Kerkstraat 9 in", "Utrecht"], ["9 rooms"]),
    ("Frau Weber Hauptstraße 12", ["wohnt Hauptstraße 12 in", "Herr Weber"], ["an der Hauptstraße"]),
    ("Bahnhofstr. 3, 80000 München", ["Bahnhofstr. 3"], ["3 Zimmer"]),
    ("Calle Mayor 5, 28013 Madrid", ["en Calle Mayor 5"], ["5 personas"]),
    ("Nora Ellis 12 High Street", ["at 12 High Street", "Ms Ellis"], ["High Street"]),
    ("Nora Ellis, 14 December", ["Ms Ellis"], ["on 14 December"]), ("Nora Ellis, Room 12", ["Ms Ellis"], ["Room 12"]),
    ("Nora Ellis\n2. Security Deposit", ["Ms Ellis"], ["2. Security Deposit", "Security Deposit"]),
  ]

  @Test("What was covered is told in every way it can be written, and nothing else is", arguments: table.indices)
  func inEveryWay(_ row: Int) {
    let (covered, told, quiet) = Self.table[row]
    let words = Telling.words(in: covered)
    let held = words.map(HeldText.init).filter { !$0.isShort }
    for page in told { #expect(held.contains { $0.isFound(in: page) }, "\(covered) in \(page): \(words)") }
    for page in quiet { #expect(!held.contains { $0.isFound(in: page) }, "\(covered) in \(page): \(words)") }
  }

  // MARK: What is no reason to ask

  @Test(
    "Nobody is told of a word that everybody uses, of a part of another word, or of what stood beside a number",
    arguments: [
      ("Justin", "Keep the key just in case the door is shut"), ("Ingrid", "The tenant is getting rid of the waste"),
      ("Alison", "The approval is on the last page"), ("Heather", "The landlord has to heat her home"),
      ("Nathan", "It is warmer in Montana than here"), ("Burger", "The Hamburger is on the menu"),
      ("Landlord", "The Landlord keeps the premises in good repair"), ("Monday", "Closed on Monday"),
      ("Class Teacher", "Class Teacher"), ("The Tenant pays the Rent on the first", "The Tenant pays the Rent"),
      ("IBAN DE89370400440532013000", "The IBAN is on the invoice"), ("SIN 046454286", "Write your SIN on each page"),
      ("NHS number 4857773456", "The NHS pays for it"),
      ("Miete 850 Euro im Monat", "Die Miete ist am Ersten zu zahlen"),
      ("Der Mieter zahlt 850 Euro", "Der Mieter haftet für Schäden"), ("9 June 1994", "19 June 1994"),
      ("Paid on 1 May 2026", "It ends in 2026"), ("open from 14:30", "at 14:30"),
      ("Mr Waters’ lease", "Water and heating are included in the rent"),
      ("the Woods’ flat", "The floor is made of wood"), ("Ms Banks’ account", "The bank keeps the original"),
    ])
  func isQuiet(_ covered: String, _ page: String) {
    #expect(!isTold(covered, page), "\(Telling.words(in: covered))")
  }

  /// Words of ordinary papers, once more on another page of them. Whoever covered *Canada* is asked about *Canada*, and
  /// that is a question that everybody understands. More of them than these would be too many.
  @Test("Of forty-four ordinary texts only those are asked about that say exactly what was covered")
  func ordinaryTexts() {
    let texts = [
      ("Justin", "Keep the key just in case the door is shut"),
      ("Justin", "Pay just in time for the first of the month"),
      ("Ingrid", "The tenant is getting rid of the waste"), ("Alison", "The approval is on the last page"),
      ("Heather", "The landlord has to heat her home"), ("Carson", "Keep the cars on the street"),
      ("Nathan", "It is warmer in Montana than here"), ("Weston", "Walk west on Main Street"),
      ("Dustin", "There is dust in the kitchen"), ("Burger", "The Hamburger is on the menu"),
      ("Landlord", "The Landlord keeps the premises in good repair"),
      ("Diagnosis", "The Diagnosis is on the next page"),
      ("Mathematics", "Mathematics and English were taught"), ("Experience", "Work Experience"),
      ("Monday", "Closed on Monday"), ("Bathroom", "Bathroom and kitchen are clean"), ("Subtotal", "Subtotal 200"),
      ("Teacher", "Signature of the Teacher"), ("Shipping", "Shipping and handling"),
      ("Skills", "Skills and Languages"),
      ("Blood pressure", "Your Blood pressure was taken"),
      ("The Tenant pays the Rent on the first", "The Tenant pays the Rent on the first"),
      ("Washing Machine", "The Washing Machine is new"), ("Purchase Order", "Purchase Order"),
      ("Physical Education", "Physical Education"), ("Smoke Detectors", "Smoke Detectors"),
      ("Class Teacher", "Class Teacher"), ("Head Teacher", "Head Teacher"), ("Science", "Science and English"),
      ("Quiet Enjoyment", "Quiet Enjoyment"), ("IBAN DE89370400440532013000", "The IBAN is on the invoice"),
      ("NHS number 4857773456", "The NHS pays for it"), ("SIN 046454286", "Write your SIN on each page"),
      ("SSN 078051120", "Write your SSN on each page"), ("BIC COBADEFFXXX", "The BIC is on the invoice"),
      ("Miete 850 Euro im Monat", "Die Miete ist am Ersten zu zahlen"),
      ("Der Mieter zahlt 850 Euro", "Der Mieter haftet für Schäden"),
      ("Le Locataire paie 850 euros", "Le Locataire garde la clé"),
      ("The Lease begins on 9 June 1994", "The Lease ends on the last day"), ("Mortgage Broker", "Mortgage Broker"),
      ("Geography", "Geography and English"), ("Asthma", "Asthma and Allergies"),
      ("Microsoft Excel", "Microsoft Excel"),
      ("Canada", "The law of Canada"),
    ]
    #expect(texts.count == 44)
    #expect(
      texts.filter { isTold($0.0, $0.1) }.map(\.0) == [
        "Mathematics", "Blood pressure", "Washing Machine", "Smoke Detectors", "Science", "Quiet Enjoyment",
        "Mortgage Broker", "Geography", "Asthma", "Microsoft Excel", "Canada",
      ])
  }

  @Test("What somebody typed is a name without capitals too, and a plain answer is none")
  func typed() {
    #expect(
      isTold("frank miller", "Frank Miller", isTyped: true) && isTold("grace young", "Grace Young", isTyped: true))
    for answer in ["yes", "none", "same as above", "not applicable", "married", "x"] {
      #expect(Telling.words(in: answer, isTyped: true).isEmpty, "\(answer)")
    }
  }

  @Test("It makes no difference which pages somebody has looked at")
  func isTheSameEverywhere() async {
    let texts = (Self.names + Self.labels).map { Hidden.Text($0, isTyped: false) }
    let sorted = await Telling.words(in: texts)
    for text in texts { #expect(sorted[text] == Telling.words(in: text.text)) }
  }
}
