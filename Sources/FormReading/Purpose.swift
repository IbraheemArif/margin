import Foundation

extension Blank.Purpose {
  /// What a label asks for, or nothing unless it is clear.
  ///
  /// The app offers a person's own details from this, so every doubt counts against it: a name is only theirs if
  /// no word of the label speaks of anyone or anything else.
  package init?(label: String) {
    let all = Self.words(in: label)
    guard !all.isEmpty, all.count <= 14 else { return nil }
    // `Address (number, street, town)` asks for what stands in front, and what stands in brackets says how. In
    // `For the club (name, signature)` it is the other way round.
    let outside = Self.words(in: label.replacing(/\([^)]*\)/, with: ""))
    if !outside.isEmpty, outside.count < all.count, let purpose = Self(outside, all, label) {
      self = purpose
    } else if let purpose = Self(all, all, label) {
      self = purpose
    } else {
      return nil
    }
  }

  /// What `words` ask for. Whose it is may stand anywhere in the whole label.
  private init?(_ words: [String], _ all: [String], _ label: String) {
    let text = " " + words.joined(separator: " ") + " "
    func has(_ phrases: [String]) -> Bool {
      phrases.contains { phrase in
        guard text.contains(" \(phrase) ") else { return false }
        // A firm in German, a signature in Italian and Spanish.
        if phrase == "firma",
          words.contains(where: {
            ["y", "e", "del", "della", "de", "di", "sello", "timbro", "data", "fecha"].contains($0)
          })
        {
          return true
        }
        return !Vocabulary.ambiguous.contains(phrase) || Vocabulary.isNothingElse(in: words, than: phrase)
      }
    }
    let isPlace = has(Vocabulary.postcode) || has(Vocabulary.city) || has(Vocabulary.address)
    let isOwn = !Self.speaksOfOthers(all, label, isPlace: isPlace)

    if has(Vocabulary.birth) && !has(["place of birth", "lieu de naissance", "geburtsort", "lugar de nacimiento"]) {
      guard isOwn, Vocabulary.isNothingElse(in: words, than: Vocabulary.birth) else { return nil }
      self = .dateOfBirth
    } else if (has(Vocabulary.signature) || Self.saysWhoSigned(words)) && !Self.isAboutSignatures(words),
      !has(Vocabulary.date) || Self.isForSigning(text, label)
    {
      self = .signature
    } else if has(Vocabulary.date) && !has(["to date"])
      || words.contains(where: { $0.count > 6 && $0.hasSuffix("datum") })
      || (2...3).contains(words.count) && words.last == "on"
    {
      // In German, Dutch and Swedish every kind of date is a word of its own: `Einzugsdatum`.
      self = .date
    } else if !isOwn || Self.onlyMentions(words) {
      return nil
    } else if has(Vocabulary.email) {
      self = .email
    } else if has(Vocabulary.phone) {
      self = .phone
    } else if has(Vocabulary.postcode) {
      self = .postcode
    } else if has(Vocabulary.wholeName) {
      self = .name
    } else if has(Vocabulary.givenName) {
      self = .givenName
    } else if has(Vocabulary.familyName) {
      self = .familyName
    } else if has(Vocabulary.city) {
      self = .city
    } else if has(Vocabulary.address) {
      self = .address
    } else if has(Vocabulary.name), Vocabulary.isNothingElse(in: words, than: Vocabulary.name) {
      self = .name
    } else {
      return nil
    }
  }

  /// `The meter at my old address showed` speaks of an address and asks for something else.
  private static func onlyMentions(_ words: [String]) -> Bool {
    let telling = words.filter { !Vocabulary.neutral.contains($0) }
    guard words.count > 5, let first = telling.first, let last = telling.last else { return false }
    return !Vocabulary.known.contains(first) && !Vocabulary.known.contains(last)
  }

  /// `Signature cards` and `Signature dishes` are things, not a place to sign.
  private static func isAboutSignatures(_ words: [String]) -> Bool {
    guard words.count == 2, words[0] == "signature", words[1].hasSuffix("s") else { return false }
    return !Vocabulary.neutral.contains(words[1]) && !Vocabulary.known.contains(words[1])
      && !Vocabulary.someoneElse.contains(words[1]) && !Signatory.isRole(words[1])
  }

  /// `Signed (parent or carer)`.
  private static func saysWhoSigned(_ words: [String]) -> Bool {
    words.count > 1 && words.first == "signed"
      && words.dropFirst().allSatisfy {
        Vocabulary.neutral.contains($0) || Vocabulary.someoneElse.contains($0) || Signatory.isRole($0)
      }
  }

  /// With both words in a label: `Signature and date` and `Place, date, signature` are there to be signed,
  /// `Signature date`, `Date signed` and `Date of signature` are not.
  private static func isForSigning(_ text: String, _ label: String) -> Bool {
    func place(_ phrases: [String]) -> Range<String.Index>? {
      phrases.compactMap { text.range(of: " \($0) ") }.min { $0.lowerBound < $1.lowerBound }
    }
    guard let signature = place(Vocabulary.signature), let date = place(Vocabulary.date) else { return true }
    let first = signature.lowerBound < date.lowerBound
    let gap =
      first
      ? signature.upperBound..<max(signature.upperBound, date.lowerBound)
      : date.upperBound..<max(date.upperBound, signature.lowerBound)
    let between = text[gap].split(separator: " ")
    if between.contains(where: { ["and", "und", "et", "y", "e", "en", "i", "og", "och", "ve"].contains($0) }) {
      return true
    }
    if label.contains(where: { ",/&+".contains($0) }) { return true }
    return first && !between.isEmpty
  }

  /// `Husband's name`, `Phone of the hospital`, `Employer`.
  private static func speaksOfOthers(_ words: [String], _ label: String, isPlace: Bool) -> Bool {
    if !Vocabulary.someoneElse.isDisjoint(with: words) { return true }
    let text = " " + words.joined(separator: " ") + " "
    if Vocabulary.othersInWords.contains(where: { text.contains(" \($0) ") }) { return true }
    // Whose it is stands before an s, or after a word like `of`.
    let owners = label.lowercased().matches(of: /([\p{L}]+)['’]s\b/).map { String($0.output.1) }
    if owners.contains(where: { !Vocabulary.neutral.contains($0) }) { return true }
    // In `Ort der Wohnung` it is still your own.
    let of = isPlace ? Vocabulary.of.subtracting(["der", "des", "for"]) : Vocabulary.of
    let articles: Set = ["the", "a", "an", "la", "le", "les", "los", "las", "il", "den", "dem"]
    let said = words.filter { !articles.contains($0) }
    for (word, next) in zip(said, said.dropFirst()) where of.contains(word) {
      if !Vocabulary.neutral.contains(next), !Vocabulary.known.contains(next), !next.allSatisfy(\.isNumber) {
        return true
      }
    }
    return false
  }

  /// The same for the name of a form field, such as `txtFirstName_2`.
  init?(fieldName: String) {
    var spaced = ""
    var last: Character = " "
    for character in fieldName.prefix(80) {
      if character.isUppercase, last.isLowercase { spaced.append(" ") }
      spaced.append(character.isLetter ? character : " ")
      last = character
    }
    self.init(label: spaced)
  }

  /// Whether the words over some blanks, or a blank's own name, say that it is about somebody else or another time:
  /// *Your employer*, *Emergency contact*, *Former addresses*, *Second applicant*, *Applicant 2*. The person's own
  /// details don't belong there, however plainly the blank itself asks for a name or an address.
  package static func isAboutOthers(_ text: String) -> Bool {
    let words = words(in: text)
    guard !words.isEmpty, words.count <= 12 else { return false }
    if words.contains(where: Vocabulary.othersInHeadings.contains) { return true }
    let joined = " " + words.joined(separator: " ") + " "
    if Vocabulary.othersInWords.contains(where: { joined.contains(" \($0) ") }) { return true }
    // `Applicant 2`, `Tenant two` and `Buyer B` are the next one.
    return zip(words, words.dropFirst()).contains { word, next in
      Vocabulary.people.contains(word)
        && (Int(next).map { $0 > 1 } ?? ["two", "three", "four", "b", "c"].contains(next))
    }
  }

  /// The words of a label that say what it asks for, without those that change nothing: *Your full name* and
  /// *Print name* both say *name*.
  package static func telling(_ label: String) -> [String] {
    words(in: label).filter { !Vocabulary.neutral.contains($0) }
  }

  /// Small letters without accents, so one spelling is enough.
  private static func words(in text: String) -> [String] {
    text.prefix(200).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
      .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ł", with: "l")
      .replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "ø", with: "o")
      .replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "’s", with: "")
      .split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }
}

/// Words for the same thing in the languages forms are most often printed in, without accents.
enum Vocabulary {
  static let birth = [
    "date of birth", "birth date", "birthdate", "dob", "d o b", "born", "born on", "geburtsdatum", "geboren am", "geb",
    "date de naissance", "ne le", "nee le", "ne e le", "fecha de nacimiento", "data di nascita", "data de nascimento",
    "geboortedatum", "data urodzenia", "fodselsdato", "fodelsedatum", "dogum tarihi", "birthday",
  ]
  static let signature = [
    "signature", "sign here", "sign inside", "sign below", "sign in the box", "signed", "signed by", "sign",
    "unterschrift", "firma", "assinatura", "handtekening",
    "podpis", "underskrift", "imza", "signatur", "initials",
  ]
  static let date = [
    "date", "dated", "datum", "fecha", "data", "dato", "tarih", "dd mm yyyy", "mm dd yyyy", "tt mm jjjj", "jj mm aaaa",
    "fait le", "am", "ort datum", "luogo e data", "lieu et date", "lugar y fecha", "local e data",
  ]
  static let email = [
    "email", "e mail", "mail", "email address", "courriel", "correo", "correo electronico", "mel", "e posta", "e post",
    "epost", "posta elettronica", "e mailadres", "emailadres", "mailadres", "e mail adresse", "mailadresse",
  ]
  static let phone = [
    "phone", "telephone", "tel", "mobile", "cell", "telefon", "telefonnummer", "telefono", "telefone", "handy",
    "portable", "movil", "cellulare", "telefoon", "mobilnummer", "cell phone", "komorka", "rufnummer", "telemovel",
    "telefoonnummer", "mobiel", "mobielnummer", "handynummer", "telefonnr", "contact number", "gsm",
    "numero de telephone",
  ]
  static let postcode = [
    "postcode", "post code", "postal code", "zip", "zip code", "zipcode", "plz", "postleitzahl", "code postal",
    "codigo postal", "cap", "kod pocztowy", "postnummer", "posta kodu", "cep",
  ]
  static let givenName = [
    "first name", "given name", "given names", "forename", "forenames", "first names", "vorname", "vornamen", "prenom",
    "prenoms", "nombre de pila", "nome proprio", "voornaam", "voornamen", "imie", "imiona", "fornavn", "fornamn",
    "firstname", "christian name", "ad",
  ]
  static let familyName = [
    "last name", "family name", "surname", "surnames", "nachname", "familienname", "nom de famille", "apellido",
    "apellidos", "cognome", "sobrenome", "apelido", "achternaam", "nazwisko", "etternavn", "efternamn", "lastname",
    "soyad", "soyadi", "nom",
  ]
  static let city = [
    "city", "town", "city town", "town city", "ort", "wohnort", "stadt", "ville", "ciudad", "citta", "cidade", "plaats",
    "woonplaats", "miasto", "miejscowosc", "sted", "localidad", "localita", "commune", "poststed", "sehir",
  ]
  static let address = [
    "address", "street", "street address", "home address", "anschrift", "adresse", "strasse", "direccion", "domicilio",
    "indirizzo", "via", "endereco", "morada", "adres", "ulica", "gateadresse", "adress", "street and number", "rue",
    "domicile", "calle", "residing at", "address line", "straat", "gata", "postadresse",
  ]
  /// These contain the words for one half of a name, so they are looked for first.
  static let wholeName = [
    "first and last name", "name and surname", "first name last name", "vor und nachname", "nom et prenom",
    "nom prenom", "nom prenoms", "prenom et nom", "nombre y apellidos", "apellidos y nombre", "nome e cognome",
    "cognome e nome", "imie i nazwisko", "ad soyad", "name vorname",
  ]
  /// Words that mean something else as soon as they stand among other words.
  static let ambiguous: Set<String> = [
    "am", "mail", "cell", "data", "sign", "ad", "nom", "via", "calle", "ort", "born", "portable", "handy", "firma",
    "cap", "mel", "nome", "geb", "signed", "rue", "domicile", "imza", "plaats", "sted", "town", "street", "movil",
    "initials", "commune", "fait le", "dated", "tel", "birthday",
  ]
  static let name = [
    "name", "full name", "your name", "print name", "printed name", "nombre", "nombre completo",
    "nome", "nome completo", "naam", "navn", "namn", "name in full",
  ]
  /// Words that point away from the person who fills in the form.
  static let someoneElse: Set<String> = [
    "company", "employer", "school", "bank", "firm", "organisation", "organization", "landlord", "agent", "emergency",
    "doctor", "physician", "gp", "dentist", "spouse", "partner", "parent", "guardian", "mother", "father", "witness",
    "supervisor", "manager", "referee", "reference", "child", "children", "pupil", "son", "daughter", "husband", "wife",
    "brother", "sister", "dependant", "dependent", "deceased", "beneficiary", "hospital", "clinic", "pharmacy",
    "business",
    "club", "team", "church", "charity", "university", "college", "pet", "animal", "horse", "dog", "cat", "product",
    "item", "account", "insurer", "insurance", "policy", "file", "project", "event", "course", "supplier", "vendor",
    "arbeitgeber", "vermieter", "kind", "kindes", "kinder", "mutter", "vater", "vaters", "ehepartner", "arzt",
    "hausarzt",
    "schule", "verein", "krankenkasse", "versicherung", "employeur", "enfant", "mere", "pere", "conjoint", "medecin",
    "ecole", "empresa", "padre", "madre", "hijo", "hija", "conyuge", "medico", "escuela", "figlio", "figlia", "coniuge",
    "azienda", "scuola", "mae", "pai", "filho", "filha", "werkgever", "kind", "dziecka", "web", "website", "domain",
    "ip",
    "user", "username", "seller", "buyer", "vehicle", "ship", "boat", "vessel", "medication", "practice", "recipient",
    "payee", "branch", "department", "nominee", "executor", "solicitor", "lawyer", "carer", "relative", "friend",
  ]
  static let othersInWords = ["contact person", "contact name", "middle name", "next of kin", "firma name"]
  /// Words over a part of a form that is about somebody else than the person who fills it in, or about another time.
  /// Things such as an account or a policy are left out: *Your account* is still the person's own.
  static let othersInHeadings: Set<String> = [
    "employer", "employers", "company", "business", "firm", "landlord", "landlady", "agent", "emergency", "doctor",
    "physician", "gp", "dentist", "spouse", "partner", "parent", "parents", "guardian", "mother", "father", "witness",
    "witnesses", "supervisor", "manager", "referee", "referees", "reference", "references", "child", "children", "son",
    "daughter", "husband", "wife", "brother", "sister", "dependant", "dependants", "dependent", "dependents",
    "beneficiary", "beneficiaries", "deceased", "hospital", "school", "bank", "solicitor", "lawyer", "executor",
    "nominee", "carer", "relative", "relatives", "friend", "kin", "property", "premises", "vehicle",
    "previous", "former", "prior", "past", "earlier", "old", "second", "third", "fourth", "other", "another",
    "additional", "joint", "co",
    "arbeitgeber", "vermieter", "ehepartner", "kind", "kinder", "mutter", "vater", "notfall", "notfallkontakt",
    "fruhere", "fruherer", "vorherige", "vorheriger", "employeur", "conjoint", "enfant", "enfants", "urgence",
    "precedente", "precedent", "ancienne", "ancien", "empresa", "conyuge", "hijo", "hijos", "emergencia", "anterior",
  ]
  /// Who may be one of several on a form, and is counted: *Applicant 2*.
  static let people: Set<String> = [
    "applicant", "tenant", "borrower", "buyer", "seller", "owner", "member", "person", "participant", "driver",
    "signatory", "party", "adult", "occupant", "resident", "director", "purchaser", "debtor", "client", "customer",
    "antragsteller", "mieter", "demandeur", "locataire", "solicitante", "inquilino",
  ]
  static let of: Set<String> = [
    "of", "for", "der", "des", "vom", "von", "du", "de", "del", "della", "dello", "di", "do", "da", "van", "av",
  ]
  /// Words that change nothing about who is meant: the person filling in the form, how to write, and fillers.
  static let neutral: Set<String> = [
    "the", "a", "an", "of", "and", "or", "in", "on", "as", "it", "is", "to", "for", "if", "any", "at", "by", "with",
    "no",
    "full", "legal", "complete", "your", "my", "own", "current", "present", "print", "printed", "please", "block",
    "capitals", "capital", "letters", "write", "type", "clearly", "applicant", "applicants", "participant", "patient",
    "client", "customer", "member", "tenant", "student", "employee", "claimant", "candidate", "signatory", "signer",
    "visitor", "guest", "holder", "resident", "volunteer", "borrower", "donor", "passenger", "traveller", "traveler",
    "person", "owner", "insured", "cardholder", "policyholder", "responsible", "registrant", "return", "income", "tax",
    "below", "above", "here", "attendee", "appears",
    "shown", "passport", "title", "mr", "mrs", "ms", "miss", "dr", "first",
    "last", "middle", "initial", "initials", "maiden", "former", "birth", "home", "work", "daytime", "evening", "main",
    "preferred", "required", "optional", "number", "nr", "incl", "including", "area", "code", "id",
    "dd", "mm", "yy", "yyyy", "tt", "jj", "jjjj", "aaaa", "aa", "gg", "day", "month", "year", "tag", "monat", "jahr",
    "ihr", "ihre", "der", "die", "das", "des", "den", "und", "oder", "bitte", "voller", "vollstandiger",
    "druckbuchstaben",
    "blockschrift", "antragsteller", "antragstellers", "antragstellerin", "teilnehmer", "teilnehmers", "teilnehmerin",
    "mieter", "mieters", "mieterin", "patienten", "patientin", "kunde", "kunden", "mitglied", "mitglieds", "person",
    "votre", "vos", "du", "de", "la", "le", "les", "et", "ou", "en", "demandeur", "complet", "usage", "usuel",
    "naissance",
    "majuscules", "locataire", "adherent", "soussigne", "su", "sus", "del", "el", "los", "y", "e", "o", "solicitante",
    "completo",
    "completos", "completa", "paciente", "inquilino", "socio", "il", "lo", "richiedente", "paziente", "cliente", "do",
    "da",
    "requerente", "titular", "volledige", "van", "het", "uw", "aanvrager", "pelne", "wnioskodawcy", "fullt", "av",
    "soker",
  ]
  /// Every word used in the lists of what a label can ask for.
  static let known: Set<String> = Set(
    (birth + signature + date + email + phone + postcode + givenName + familyName + city + address + wholeName + name)
      .flatMap { $0.split(separator: " ").map(String.init) }
  )
  .subtracting(["contact"])

  /// Whether a label consists of one phrase, words just as well known, and fillers.
  static func isNothingElse(in words: [String], than phrase: String) -> Bool {
    isNothingElse(in: words, than: [phrase])
  }

  static func isNothingElse(in words: [String], than phrases: [String]) -> Bool {
    words.allSatisfy { word in
      neutral.contains(word) || word.allSatisfy(\.isNumber) || known.contains(word)
    }
  }
}
