import DeskKit
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// What gives something away by itself. Both halves were reported on 19 December 2026: that blacking out the same
/// elsewhere *doesn't work correctly*, and that a common word like *Address* stopped a copy. The repair for the second
/// half missed names like *Grace Young*, so both are here, side by side.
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

  @Test("There are at least sixty of each")
  func areEnough() { #expect(Set(Self.names).count >= 60 && Set(Self.labels).count >= 60) }

  @Test("A name is a name, also if each of its words is in the dictionary", arguments: names)
  func isName(_ name: String) {
    #expect(Telling.isName(name) && !Telling.isOrdinary(name))
    #expect(Telling.isName(name + ",") && Telling.parts(of: name).first == name)
  }

  @Test("With the family name first it is a name as well", arguments: turnedRound)
  func isNameTurnedRound(_ name: String) {
    #expect(Telling.isName(name) && Telling.parts(of: name).contains(name), "\(Telling.words(in: name))")
  }

  @Test("A label or a heading is no name, and nobody is asked about it", arguments: labels)
  func isLabel(_ label: String) {
    #expect(Telling.isOrdinary(label) && Telling.parts(of: label).isEmpty, "\(Telling.words(in: label))")
  }

  @Test(
    "A name in the middle of other words is looked for by itself",
    arguments: [
      ("Tenant Name Nora Ellis", "Nora Ellis"), ("Applicant: Grace Young", "Grace Young"),
      ("Let to Frank Miller, born 1990", "Frank Miller"), ("Grace Young Date of Birth", "Grace Young"),
      ("paid by Grace on Monday", "Grace"), ("signed by Mr Miller today", "Mr Miller"),
      ("signed by Mr Okafor today", "Okafor"), ("Name: Wood, Mark", "Wood, Mark"),
      ("Young, Grace M.", "Young, Grace M."),
      ("paid by Miller on Monday", "Miller"), ("paid by Grace, Mark and Rose", "Grace"),
      ("Mark and Grace Young", "Mark"), ("Grace & Mark Young", "Grace"), ("Bill and Rose Main", "Bill"),
      ("Nora Ellis, Olive Hart", "Olive Hart"), ("Nguyễn Văn An and others", "Nguyễn Văn An"),
      ("FRANK MILLER TO PAY", "FRANK MILLER"),
      ("the lease of Maria de la Cruz ends", "Maria de la Cruz"), ("Frank Miller’s deposit", "Frank Miller"),
      ("NAME MARK WOOD", "MARK WOOD"),
    ])
  func inTheMiddle(_ text: String, _ name: String) {
    #expect(Telling.words(in: text).contains(.init(name, .name)), "\(Telling.words(in: text))")
  }

  /// What stands around a name when black covers more than the name. A word by itself needs a sign that parts it from a
  /// label behind it: *Swimming Area* is no Mr Swimming.
  nonisolated static let around: [(before: String, after: String, isForOneWord: Bool)] = [
    ("Tenant: ", "", true), ("Tenant ", "", true), ("Dr ", "", true), ("", " MD", true), ("", " Jr.", true),
    ("", ", 9 June 1994", true), ("", ", born 9 June 1994", true), ("", " / Mark Wood", true),
    ("Mark Wood / ", "", true),
    ("Mark Wood/", "", true), ("Mark Wood & ", "", true), ("", " + Mark Wood", true), ("• ", " • Mark Wood", true),
    ("(", ")", true), ("“", "”", true), ("", " (tenant)", true), ("called “", "” here", true), ("", " – tenant", true),
    ("Tenant: Dr ", " PhD, 9 June 1994", true), ("The Tenant (", ") pays", true), ("the lease of ", " ends", true),
    ("", " Tenant", false), ("Tenant Name ", " Date of Birth", false), ("", " Signature", false),
  ]

  @Test("If black covers more than a name, the name by itself is looked for as well", arguments: names)
  func isFoundInMore(_ name: String) {
    let wanted = HeldText.words(of: name).joined()
    let isOneWord = !name.contains(" ")
    let hasTitle = name.hasPrefix("Dr") || name.hasPrefix("Mrs")
    for (before, after, isForOneWord) in Self.around where isForOneWord || !isOneWord {
      // Nobody has two.
      if hasTitle, (before + after).contains(/Dr|MD|Jr/) { continue }
      let text = before + name + after
      let found = Telling.words(in: text).filter { $0.kind == .name }.map { HeldText.words(of: $0.text).joined() }
      #expect(found.contains(wanted), "\(text): \(Telling.words(in: text).map(\.text))")
    }
  }

  /// A dictionary knows most first names, and *Smith* as well.
  @Test(
    "Every first name that the app knows is told in a sentence and after a family name, whatever languages are set",
    arguments: [["en"], ["en", "fr", "de", "es", "it", "nl", "pt"]])
  func everyFirstName(_ languages: [String]) {
    let before = Telling.languages
    defer { Telling.languages = before }
    Telling.languages = languages
    #expect(EverydayNames.given.count > 500)
    for name in EverydayNames.given.sorted() {
      let name = name.capitalized
      func tells(_ text: String, _ wanted: String) -> Bool {
        Telling.words(in: text).contains { $0.kind == .name && $0.text == wanted }
      }
      #expect(tells("Smith, \(name)", "Smith, \(name)"), "Smith, \(name)")
      // *Paid by April* says when.
      if ["April", "May", "June", "August"].contains(name) { continue }
      #expect(tells("paid by \(name) on Monday", name), "paid by \(name) on Monday")
    }
  }

  @Test(
    "What a name ends with in a sentence isn't a part of it",
    arguments: [
      ("Mark Wood’s", "Mark Wood"), ("Mark Wood's", "Mark Wood"), ("Grace’s", "Grace"),
      ("the lease of Mark Wood’s ends", "Mark Wood"),
      ("(Nora Ellis’s)", "Nora Ellis"), ("Woods’", "Woods"), ("the Woods’ lease", "Woods"),
      ("the Woods’ lease", "Wood"),
      ("Mark Woods’", "Mark Woods"), ("Mark Woods’", "Mark Wood"), ("Mrs Green’s", "Mrs Green"),
    ])
  func possessive(_ text: String, _ name: String) {
    #expect(Self.names(in: text).contains(HeldText.words(of: name)), "\(Telling.words(in: text))")
  }

  /// As they are looked for: without the points and the case of letters.
  static func names(in text: String) -> [[String]] {
    Telling.words(in: text).filter { $0.kind == .name }.map { HeldText.words(of: $0.text) }
  }

  @Test(
    "A family name that forms use as a word belongs to the name beside it, and is a label by itself",
    arguments: [
      "Holder, Eric", "Eric Holder", "Eric M. Holder", "Male, Grace", "Weeks, Ruth", "Ruth Weeks", "Gross, Terry",
      "Records, George", "Forms, Betty", "Rooms, Jan", "Loan, Nguyen", "Wood, Miller", "Taylor, Mason",
    ])
  func familyNamesOfForms(_ name: String) {
    #expect(Telling.isName(name), "\(Telling.words(in: name))")
    let more = "Tenant: \(name), 9 June 1994"
    #expect(Self.names(in: more).contains(HeldText.words(of: name)), "\(Telling.words(in: more))")
  }

  @Test("What somebody typed is a name without capitals too, and a plain answer is none")
  func typed() {
    #expect(Telling.words(in: "frank miller", isTyped: true).first?.kind == .name)
    #expect(Telling.words(in: "frank miller").first?.kind == .ordinary)
    for answer in ["yes", "none", "same as above", "not applicable", "married", "x"] {
      #expect(Telling.words(in: answer, isTyped: true).allSatisfy { $0.kind == .ordinary }, "\(answer)")
    }
  }

  /// The dictionaries are those of the languages that somebody has set. More of them know more words, and none of that
  /// may turn a name into an ordinary word.
  @Test(
    "It makes no difference which languages somebody has set",
    arguments: [["en-US"], ["en-CA", "fr-CA"], ["fr-FR", "de-DE", "en-GB"], ["de-DE"], ["es-ES", "it-IT", "pt-PT"]])
  func inEveryLanguage(_ languages: [String]) {
    let before = Telling.languages
    defer { Telling.languages = before }
    Telling.languages = languages
    for name in Self.names + Self.turnedRound { #expect(Telling.isName(name), "\(name) in \(languages)") }
    for label in Self.labels + Self.labelsElsewhere { #expect(Telling.isOrdinary(label), "\(label) in \(languages)") }
    #expect(Telling.words(in: "signé par Boulanger hier").contains { $0.text == "Boulanger" && $0.kind == .name })
  }

  /// On forms of a country with two languages.
  nonisolated static let labelsElsewhere = [
    "Address/Adresse", "Name / Nom", "Adresse", "Nom", "Prénom", "Date de naissance", "Numéro de téléphone",
    "Signature",
    "Code postal", "Montant total", "Geburtsdatum", "Vorname", "Straße", "Unterschrift", "Dirección", "Apellido",
  ]

  @Test("It makes no difference which pages somebody has looked at")
  func isTheSameEverywhere() async {
    let texts = (Self.names + Self.labels).map { Hidden.Text($0, isTyped: false) }
    let sorted = await Telling.words(in: texts)
    for text in texts { #expect(sorted[text] == Telling.words(in: text.text)) }
  }
}
