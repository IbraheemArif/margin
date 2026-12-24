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
    "For Official Use Only", "Please Print Clearly", "Summer Term", "Church Address", "Long Term Care", "Nursing Home",
    "the kitchen", "heating costs", "Yes", "None", "on the first of the month", "Every tenant keeps the key",
    "The Tenant shall keep the Premises in good repair",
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
      ("Nora Ellis", "ELLIS", true), ("Nora Ellis", "ellis84@mail.ca", true), ("Nora Ellis", "Nora", true),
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
      // *Paid by April* says when.
      if ["April", "May", "June", "August"].contains(name) { continue }
      #expect(isTold("paid by \(name) on Monday", "It was \(name)"), "paid by \(name) on Monday")
    }
  }

  @Test(
    "A single word that everybody uses is somebody after a title, and where nothing else has a capital",
    arguments: [
      ("signed by Mr Miller today", "Miller"), ("paid by Miller on Monday", "Miller"), ("Mrs Green’s", "Green"),
      ("Dr. Stone MD", "Stone"), ("the Woods’ lease", "Woods"), ("Nguyễn Văn An and others", "Nguyễn Văn An"),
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
      ("Email: nora.ellis@mail.ca", "Write to nora.ellis@mail.ca after six"),
      ("grace.young@mail.com", "Write to grace.young@mail.com after six"), ("rose@hill.org", "rose@hill.org"),
      ("Contact Nora Ellis, nora.ellis@mail.ca", "Write to nora.ellis@mail.ca after six"),
      ("See www.woodworks.com for more", "www.woodworks.com"), ("woodworks.com", "Look at woodworks.com/tables"),
      ("Address 12 Harbour Street", "She lives at 12 Harbour Street in spring"),
    ])
  func withItsLabel(_ covered: String, _ page: String) {
    #expect(isTold(covered, page), "\(Telling.words(in: covered))")
  }

  @Test("A number is called with the letters that belong to it, and what is written in two cells isn't one number")
  func namesOfNumbers() {
    #expect(Telling.words(in: "Passport AB 123 456, checked").map(\.text) == ["AB 123 456"])
    #expect(Telling.words(in: "1,250.00\t1,300.00").map(\.text) == ["1,250.00", "1,300.00"])
    #expect(Telling.words(in: "SIN 046 454 286").map(\.text) == ["046 454 286"])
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

  @Test("What somebody typed is a name without capitals too, and a plain answer is none")
  func typed() {
    #expect(isTold("frank miller", "Frank Miller", isTyped: true) && !isTold("frank miller", "Frank Miller"))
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
