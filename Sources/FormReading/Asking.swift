import Foundation

/// How much some printed words sound like they ask for an answer, the way a person hears it.
///
/// `Name:` and `Reason for leaving` ask. `Second quarter` says what something is, `12,480` is an answer and
/// `The gate closes at nine.` tells. Nobody could list all words that ask, so a missing word only means that
/// the rest of the page has to speak for the blank.
struct Asking {
  /// Evidence for a blank next to these words, or against it. See ``Evidence``.
  let weight: Double
  /// The words only make sense with an answer.
  var isClear: Bool { weight >= 1.3 }

  init(_ text: String) {
    let text = text.trimmingCharacters(in: .whitespaces)
    let plain = Self.plain(text)
    let words = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    let letters = text.count { $0.isLetter }
    let digits = text.count { $0.isNumber }
    let isMarked = text.last.map { ":：?？=".contains($0) } == true || text.hasSuffix(":*") || text.hasSuffix(": *")

    if Self.saysWhatFollows(text, words) {
      weight = -1.6
    } else if Self.countsParts(plain) {
      weight = -1.2
    } else if isMarked, letters + digits > 0 {
      weight = words.count > 16 ? 1.4 : 2.2
    } else if letters < 2 {
      // `1.` and `b)` count questions. Other numbers are answers.
      weight = digits > 0 && !(text.hasSuffix(".") || text.hasSuffix(")")) ? -1.4 : 0
    } else if digits > letters {
      weight = -1.4
    } else {
      let first = Self.firstPart(of: text)
      let isSentence = Self.isSentence(text, words)
      if text.firstMatch(of: /^[0-9]+\s+\p{Ll}/) != nil {
        // `250 g flour` is an amount of something.
        weight = -1
      } else if Self.tells(plain) || Self.namesPlace(text) {
        weight = -1.2
      } else if Blank.Purpose(label: first) != nil {
        weight = isSentence ? 1.2 : words.count > 8 ? 1.6 : 2
      } else if let place = Self.asks(Self.plain(first)) {
        // The word that asks stands at one end: `Reason for leaving`, `Emergency contact`.
        weight = isSentence ? 0.4 : place == .middle ? 0.8 : words.count > 8 ? 1 : 1.5
      } else if isSentence {
        weight = Self.orders(words) ? 1 : -1.3
      } else if words.count > 9 {
        weight = -0.6
      } else {
        weight = text.first?.isLowercase == true ? 0 : words.count <= 5 ? 0.4 : 0
      }
    }
  }

  /// For words that end right where a line begins. Whatever stands behind a colon there can't be the answer, because
  /// the place for it is still to come: `Child 1: Name ____`, `Total due: USD ____`, `Tel.: +44 ____`.
  static func inFront(of line: String) -> Double {
    let own = Asking(line).weight
    guard own < 1.3, let colon = line.firstIndex(where: { ":：".contains($0) }) else { return own }
    let after = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    // A whole number or address is an answer all the same, with the end of its line left over.
    guard after.count(where: \.isNumber) < 5, !after.contains("@") else { return own }
    return max(0.4, Asking(String(line[..<colon])).weight, Asking(after).weight)
  }

  /// Whether words do nothing but ask: `Phone` and `Street and number`, but not `Phone repairs` or `Date of hearings`.
  static func isNothingElse(_ text: String) -> Bool {
    let words = plain(firstPart(of: text)).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    return words.contains {
      asking.contains($0) || Vocabulary.known.contains($0) || $0.count > 7 && endings.contains(where: $0.hasSuffix)
    }
      && words.allSatisfy { word in
        asking.contains(word) || fillers.contains(word) || of.contains(word) || Vocabulary.neutral.contains(word)
          || Vocabulary.known.contains(word) || word.allSatisfy(\.isNumber)
          || word.count > 7 && endings.contains(where: word.hasSuffix)
      }
  }

  // MARK: - Reading it

  static func plain(_ text: String) -> String {
    let text = text.prefix(240)
    // Most words are as plain as they can be, and looking for accents takes far longer than this.
    if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
    return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
      .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ł", with: "l")
      .replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "ø", with: "o")
      .replacingOccurrences(of: "æ", with: "ae")
  }

  /// `1 Name (as shown on your passport). Do not leave this empty.` asks for what stands before the rest.
  private static func firstPart(of text: String) -> String {
    var text = Substring(text)
    if let number = text.firstMatch(of: /^\(?[0-9]{1,3}[a-z]?[.)]?\s+/) { text = text[number.range.upperBound...] }
    let end = text.indices.dropFirst(2).first { index in
      let next = text.index(after: index)
      return "([–—".contains(text[index]) || ".;".contains(text[index]) && next < text.endIndex && text[next] == " "
    }
    return String(end.map { text[..<$0] } ?? text)
  }

  private static func isSentence(_ text: String, _ words: [String]) -> Bool {
    guard words.count >= 4, let last = text.last else { return false }
    return ".!".contains(last) && words.last.map { $0.count > 2 || $0.allSatisfy(\.isNumber) } == true
  }

  /// `Photographs: Tom Hale`. The answer stands behind the colon.
  private static func saysWhatFollows(_ text: String, _ words: [String]) -> Bool {
    guard let colon = text.firstIndex(where: { ":：".contains($0) }) else { return false }
    let before = text[..<colon]
    let after = text[text.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: " *.:"))
    guard before.filter(\.isLetter).count >= 2, after.count >= 2, !after.hasPrefix("(") else { return false }
    // `Emergency contact: Phone` goes on asking.
    let rest = plain(after)
    if text.last.map({ ":：?？".contains($0) }) == true { return false }
    return Blank.Purpose(label: after) == nil && asks(rest) == nil
  }

  /// `Step 2: Dependants` and `Part B` are headings, whatever word comes after them.
  private static func countsParts(_ plain: String) -> Bool {
    let words = plain.split { !$0.isLetter && !$0.isNumber }.prefix(2).map(String.init)
    guard words.count == 2, let first = words.first, let count = words.last, parts.contains(first) else { return false }
    return count.count <= 2 && count.allSatisfy(\.isNumber) || count.count == 1 && "abcdefgh".contains(count)
      || count.count <= 4 && count.allSatisfy("ivx".contains)
  }

  private static let parts: Set<String> = [
    "step", "part", "section", "chapter", "page", "teil", "abschnitt", "schritt", "seite", "partie", "etape",
    "rubrique",
    "parte", "seccion", "sezione", "deel", "krok", "del",
  ]

  /// `Please describe …` and `List all …` tell someone to write.
  private static func orders(_ words: [String]) -> Bool {
    words.count <= 16 && words.prefix(3).contains { Self.commands.contains($0) }
  }

  private enum Place {
    case end, middle
  }

  private static func asks(_ plain: String) -> Place? {
    let words = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    guard words.count <= 12 else { return nil }
    if words.count <= 3, words.contains(where: { askingAlone.contains($0) }),
      words.allSatisfy({ asking.contains($0) || fillers.contains($0) })
    {
      return .end
    }
    // `Number of guests`, `Type of payment`.
    if words.count > 2, asking.contains(words[0]) || kinds.contains(words[0]), of.contains(words[1]) { return .end }
    // Long words are put together from shorter ones in some languages: `Kontonummer`, `Telefoonnummer`.
    func isAsking(_ word: String) -> Bool {
      asking.contains(word) && !askingAlone.contains(word) || word.count > 7 && endings.contains { word.hasSuffix($0) }
    }
    if let place = words.indices.first(where: { isAsking(words[$0]) }) {
      let last = words.lastIndex(where: isAsking) ?? place
      return place <= 1 || last == words.count - 1 ? .end : .middle
    }
    return otherScripts.contains { plain.contains($0) } ? .end : nil
  }

  /// Words that belong to a finished page however much they sound like a question.
  private static func tells(_ plain: String) -> Bool {
    let words = plain.split { !$0.isLetter && !$0.isNumber }.prefix(2).map(String.init)
    guard words.count == 2, words[1].contains(where: \.isNumber) else { return false }
    return ["figure", "fig", "table", "abb", "abbildung", "tabelle", "tableau", "figura", "tabla", "chart", "exhibit"]
      .contains(words[0])
  }

  /// `Town of Easton`, but not `Town of birth`.
  private static func namesPlace(_ text: String) -> Bool {
    let words = text.split(separator: " ", maxSplits: 2)
    return words.count == 3 && places.contains(String(words[0])) && ["of", "de", "di"].contains(words[1])
      && words[2].first?.isUppercase == true && words[2].dropFirst().first?.isLowercase == true
  }

  private static let places: Set<String> = [
    "Town", "City", "Village", "County", "State", "Province", "Stadt", "Ville", "Ciudad", "Comune",
  ]
  private static let fillers: Set<String> = [
    "the", "of", "and", "no", "or", "in", "und", "et", "y", "de", "du", "der", "des",
  ]
  private static let of: Set<String> = ["of", "for", "der", "des", "von", "de", "du", "del", "di", "da", "do", "van"]
  private static let kinds: Set<String> = ["type", "kind", "art", "tipo", "soort", "rodzaj"]

  private static let commands: Set<String> = [
    "describe", "explain", "list", "specify", "state", "indicate",
    "beschreiben", "angeben", "nennen", "indiquez", "precisez", "decrivez", "indique", "describa", "especifique",
    "indicare", "descrivere", "specificare", "descreva", "beschrijf", "vermeld", "opisz", "podaj", "beskriv",
  ]

  /// What forms ask for in the languages they are most often printed in, without accents.
  private static let asking: Set<String> = {
    let words = """
      name names surname surnames forename initials address street city town village county state province country
      postcode zip phone telephone mobile cell fax email date dob time signature signatures signed sign age sex gender
      nationality citizenship occupation profession employer position relationship relation reason reasons comments
      comment remarks remark notes observations details description describe explain amount quantity qty number title
      status height weight size allergies medication medications medicines diagnosis symptoms registration make model
      mileage serial account iban bic swift branch holder policy claim passport licence license id identification
      department supervisor manager witness approved checked received prepared submitted requested authorised authorized
      by from to until arrival departure guests adults children dependants dependents birth language languages specify
      other others applicant participant tenant landlord client customer patient parent guardian student employee
      member buyer seller owner contractor secretary treasurer chair chairman chairperson president director
      representative inspector notary physician doctor dentist deposit balance rent salary income wage hours rate
      reference ref invoice order vehicle plate room unit apt apartment suite hobbies skills experience education
      degree school institution emergency contact phone dose frequency issued expires expiry valid
      vorname nachname familienname geburtsname anschrift adresse strasse hausnummer ort wohnort plz postleitzahl
      telefon handy datum unterschrift geburtsdatum geburtsort staatsangehorigkeit beruf arbeitgeber familienstand
      geschlecht alter grund bemerkung bemerkungen anmerkungen betrag anzahl menge nummer kennzeichen kontoinhaber
      bankverbindung krankenkasse versichertennummer antragsteller mieter vermieter kaufer verkaufer zeuge
      erziehungsberechtigter erziehungsberechtigte ansprechpartner firma abteilung beginn ende dauer zeitraum uhrzeit
      marke modell fahrgestellnummer kilometerstand zahlerstand steuernummer personalnummer mitgliedsnummer
      nom prenom prenoms adresse rue ville pays telephone courriel naissance nationalite profession employeur motif
      montant nombre numero signature fait lieu remarques observations titulaire beneficiaire representant locataire
      bailleur vendeur acheteur temoin duree debut fin heure age sexe qualite objet immatriculation
      nombre apellido apellidos direccion domicilio calle ciudad pais telefono correo fecha firma nacimiento
      nacionalidad profesion empresa motivo importe cantidad numero observaciones titular beneficiario solicitante
      arrendador arrendatario testigo duracion inicio hora edad sexo dni nif matricula localidad provincia
      cognome indirizzo via citta paese data nascita nazionalita professione azienda importo quantita numero note
      osservazioni intestatario richiedente locatore conduttore testimone durata inizio fine ora eta sesso targa luogo
      sobrenome apelido endereco morada cidade assinatura nascimento nacionalidade profissao valor quantidade
      observacoes requerente senhorio inquilino testemunha duracao idade matricula localidade
      naam voornaam achternaam adres straat plaats woonplaats land handtekening geboortedatum nationaliteit beroep
      werkgever reden bedrag aantal nummer opmerkingen rekeninghouder huurder verhuurder getuige duur begin einde
      imie nazwisko adres ulica miasto miejscowosc kraj podpis urodzenia obywatelstwo zawod pracodawca powod kwota
      ilosc numer uwagi wnioskodawca najemca wynajmujacy swiadek godzina pesel
      navn namn fornavn etternavn fornamn efternamn adresse adress gate gata sted ort dato datum underskrift
      underskrifter namnteckning fodselsdato fodelsedatum personnummer statsborgerskap yrke arbeidsgiver belop antall
      antal merknader anmarkningar telefonnummer mobil epost poststed
      ad adi soyadi adres sehir ulke telefon tarih imza dogum uyruk meslek isveren tutar adet numara aciklama
      jmeno prijmeni adresa ulice mesto podpis narozeni telefon castka pocet cislo poznamka
      nimi sukunimi etunimi osoite katu paikkakunta puhelin paivays allekirjoitus syntymaaika ammatti maara
      nev cim utca varos telefon kelt alairas szuletesi foglalkozas osszeg megjegyzes
      """
    return Set(words.split(whereSeparator: \.isWhitespace).map(String.init))
  }()

  /// Words that ask only when they stand almost alone. In a sentence they mean something else.
  private static let askingAlone: Set<String> = Set(
    """
    by from to until other others land fine ad gate note notes ora eta nev cim ort begin state country unit room
    number no time amount order make model child children title position status language school class hours rate
    issued valid reference claim plate degree skills guests adults contact details description quantity qty member
    owner president director experience education phone cell
    applicant participant tenant landlord client customer patient parent guardian student employee buyer seller
    contractor secretary treasurer chair chairman chairperson representative inspector notary physician doctor dentist
    manager supervisor witness emergency holder branch department school policy passport vehicle deposit balance rent
    salary income wage dose medicine medicines medication serial invoice account registration occupation profession
    position relationship street city town village strasse ort wohnort rue ville calle ciudad localidad via citta rua
    cidade straat plaats woonplaats ulica miasto gata sted county state province nombre objet heure data firma kraj
    """.split(whereSeparator: \.isWhitespace).map(String.init))

  private static let endings = [
    "name", "nummer", "datum", "adresse", "anschrift", "unterschrift", "betrag", "naam", "adres", "handtekening",
    "nummer", "nimi", "numero", "tag", "ort", "grund", "zeit", "inhaber", "nehmer", "geber", "signature",
  ]

  /// Languages that don't put spaces between words, or that use letters of their own.
  private static let otherScripts = [
    "氏名", "名前", "住所", "電話", "生年月日", "署名", "申込日", "職業", "年齢", "性別", "備考", "日付", "印",
    "姓名", "地址", "電話", "电话", "出生", "签名", "簽名", "日期", "性别", "职业", "备注", "身份证",
    "성명", "이름", "주소", "전화", "생년월일", "서명", "날짜",
    "ονομα", "επωνυμο", "επιθετο", "διευθυνση", "τηλεφωνο", "υπογραφη", "ημερομηνια", "επαγγελμα", "πολη",
    "имя", "фамилия", "отчество", "адрес", "телефон", "подпись", "дата", "профессия", "город", "сумма", "підпис",
    "прізвище",
  ]
}

/// Remembers what was made of the words of one page.
final class Heard {
  private var askings: [String: Asking] = [:]
  private var purposes: [String: Blank.Purpose?] = [:]

  func asking(of text: String) -> Asking {
    if let known = askings[text] { return known }
    let asking = Asking(text)
    askings[text] = asking
    return asking
  }

  func purpose(of text: String) -> Blank.Purpose? {
    if let known = purposes[text] { return known }
    let purpose = Blank.Purpose(label: text)
    purposes[text] = purpose
    return purpose
  }
}
