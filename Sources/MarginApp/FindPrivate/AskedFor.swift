import Foundation
import MarginUI

/// What papers call what stands beside, under or after some words: *Tenant*, *Account no.*, *Né le*.
///
/// This is one table, by what is asked for and then by language. A new country is a line. The words are in small letters
/// and without accents. Those written in capitals only count in capitals, because *sin* and *pan* are words as well.
struct AskedFor: Sendable {
  enum Answer: Hashable, Sendable {
    case kind(PrivateKind)
    /// Whoever stands behind it, which can be an office too: *From*, *Contact*, *Owner*.
    case anybody
    /// Somebody: by name if letters stand there, and by number if digits do. *Patient*, *Customer*, *Member*.
    case somebody
    /// What an office calls somebody's papers. It only leads to them if it is long enough to be theirs alone.
    case reference
    /// Which bank it is. Everybody there has the same, so it only says something beside an account.
    case bank
    /// The number of a form, a bill or a thing, which stands on many papers.
    case nothing

    var isNobodys: Bool { self == .nothing || self == .bank }
  }

  /// Some words that ask for something, among others.
  struct Label: Equatable, Sendable {
    /// Among the tokens that were given.
    var tokens: Range<Int>
    var answer: Answer
    /// *Account no.*, and not only *Account*: a number follows.
    var isNumbered: Bool
  }

  /// They count on every page, because many forms have English beside their own language.
  private static let english: [(Answer, String)] = [
    (
      .kind(.tax),
      """
      social security; social insurance; SSN; ssn; s.s.n; SIN; S.I.N; SINs; national insurance; NINO
      NI number; NI no; NIN; tax id; tax identification; tax file; taxpayer; taxpayer id
      taxpayer identification; TIN; ITIN; EIN; TFN; UTR; ATIN; unique taxpayer reference; employer id
      employer identification; tax reference; tax ref; tax number; tax no; passport; travel document
      identity card; id card; national id; identification; identity; personal no
      personal number; personal identification; citizen; alien registration; uscis; green card
      residence permit; residence card; permit; visa no; visa number; birth certificate; driving licence
      driving license; driver licence; driver license; driver's licence; driver's license; drivers licence
      drivers license; driver's licenses; licence; license; licence number; license number; state id; medicare
      medicaid; health card; health insurance; health number; NHS; NHS number; care card; PPS; PPSN; NRIC
      aadhaar; PAN; pupil number; UPN; unique pupil
      """
    ),
    (
      .kind(.number),
      """
      id; id no; id number; rx; rx no; prescription no; prescription number; your reference; your ref; v ref; vos references; ihr zeichen; su ref; vostro rif; uw kenmerk; booking ref; booking code; booking; pnr; confirmation; confirmation code; ticket number; ticket no
      e-ticket; emp code; employee code; uan; pf no; esi no; account; accounts; account no; bank a/c
      bank account no; acct; a/c; IBAN; iban; card; card ending; credit card; debit card; bank account
      savings account; checking account; current account; SAV; CHK; savings; checking; loan; mortgage; policy
      policy no; insurance id; insurance no; insurance number; subscriber; group no; group number; plan id
      certificate no; certificate number; medical record; MRN; mrn; chart no; chart number; claim; claim no
      claims; membership; frequent flyer; loyalty; contract no; contract number; agreement no
      agreement number; vendor; super fund member; pension; payroll no; staff no; staff id; personnel no
      user id; username; login; registration no; enrolment no; enrollment no; matriculation; booking reference
      confirmation number; direct debit; mandate
      """
    ),
    (
      .reference,
      """
      reference; reference no; ref; file; file no
      file number; case; case no; case number; matter; docket; dossier
      """
    ),
    (
      .kind(.birth),
      """
      date of birth; date and place of birth; place and date of birth; birth date; birthdate; birthday; DOB; dob; d.o.b; born; born on; born the; bday
      """
    ),
    (
      .kind(.name),
      """
      name; names; full name; legal name; first name; last name; middle name; given name; given names; surname
      family name; maiden name; forename; forenames; preferred name; known as; also known as
      formerly known as; alias; aka; print name; printed name; name of insured; name of patient; insured name
      policy holder; account holder; passenger name; passenger; card holder; account name; name on account
      name on the account; account of; holder; beneficiary; payee; signature; signature of; signed; signed by
      witness; witnesses; witnessed by; in the presence of; tenant name; landlord name; next of kin
      emergency contact; in an emergency call; parent or guardian; parent or carer; parents; guardian; spouse
      spouse name; husband; wife; mother; father; children; dependants; dependents; sibling; doctor; physician
      ordering physician; referring physician; ordered by; attending; pcp; gp; dentist; provider name; surgeon
      teacher; class teacher; head teacher; officer; notary; driver; coach; player; players; attendee
      attendees; participants; delegate; executor; executors; trustee; trustees; testator; testatrix; heir
      heirs; deceased; victim; suspect; complainant; informant; registrar; tech; technician; advisor; adviser; landlord; landlady; landlords; lessor; lessee; tenants
      occupants; residents; co-borrower; guarantor; co-signer; supervised by; line manager; interviewer
      referee; referees; applicants; plaintiff; defendant; petitioner; respondent; appellant; attn; attention
      for the attention of; c/o; care of; emp name; employee name; student name; customer name; patient name
      client name
      """
    ),
    (
      .anybody,
      """
      from; to; cc; bcc; contact; contact person; contact name; owner; owners; agent; attorney; solicitor
      buyer; purchaser; seller; vendor name; borrower; lender; debtor; creditor; payer; donor; grantor
      grantee; settlor; title holder; author; authors; sender; recipient; bill to; billed to; sold to; ship to
      deliver to; mail to; mailed to; invoice to; paid to; pay to; pay to the order of; payable to; paid in by
      copy to; copies to; prepared by; approved by; reviewed by; authorised by; authorized by; issued by
      dictated by; collected by; received by; delivered by; done by; seen by; checked by; requested by
      interpreter; trader; manager; supervisor; reports to; reported to; principal; nurse; carer; parent
      child; dependant; dependent; occupant; investigator; adjuster; shipper; consignee; who; whom
      """
    ),
    (
      .somebody,
      """
      patient; customer; client; member; employee; emp; student; pupil; tenant; subscriber; policyholder
      cardholder; candidate; insured; claimant; taxpayer name; participant; donor; volunteer; guest; user
      learner; resident; prisoner; applicant; customer no; client no; member no; employee no; student no
      patient no; member id; customer id; client id; employee id; student id; patient id; user no; holder's no
      subscriber id; customer account; customer ref; customer reference
      """
    ),
    (
      .kind(.address),
      """
      address; addresses; home address; mailing address; postal address; street address; street
      current address; billing address; permanent address; previous address; former address; residence
      residing at; resident at; living at; lives at; lives in; domiciled at; of residence; address given
      property address; premises; home; home let; city; town; city state; city state zip; zip; zip code
      postcode; postal code; town or city; where the power goes; service address; delivery address
      site address; correspondence address
      """
    ),
    (
      .kind(.phone),
      """
      direct line; direct dial; phone; phones; phone number; mobile number; mobile no; parent's mobile
      whatsapp number; telephone; tel; tel.-nr; home phone; cell phone; work phone; mobile; mobile phone; cell
      cellphone; fax; ph; mob; call; ring; text; whatsapp; reached at; reach me at; contact number
      daytime phone; evening phone; phone and email; phone or address
      """
    ),
    (
      .kind(.email),
      """
      email; e-mail; e-mail address; email address; mail
      """
    ),
    (
      .kind(.company),
      """
      company; company name; business name; employer; employer's name; name of employer; bank; name of bank
      bank name; insurance company; insurer; firm; organisation; organization; practice; school; hospital
      clinic; laboratory; lab; supplier; provider; carrier
      """
    ),
    (
      .bank,
      """
      routing; routing number; routing no; aba; aba number; sort code; bsb; bsb number; transit; transit number
      transit no; institution number; institution no
      """
    ),
    (
      .nothing,
      """
      omb; omb no; omb number; omb control; omb control no; omb control number; omb approval; omb approval no; omb approval number
      approval no; approval number; form approved; edition; edition date; doc id; doc ref; nsn; ean; gtin; upc
      vehicle; make; model; make and model; position; designation; dept; flight; fare; fare basis; class; seat; bag; terms; goods; qty; hs code
      origin; country of origin; container; seal; job; job no; extension; ext; diagnosis; diagnoses; allergies
      medications; kit; ifsc; tds; esi; hra; lop; gross; net; inv; our reference; our ref; n ref; nos references; unser zeichen; nuestra ref; nostro rif; ons kenmerk; microchip; chip no; chip number; p/n; part number; vin no; dtc; roll no; inv no; narrative; remarks; invoice
      invoice no; invoice number; bill; bill no; bill number; receipt; receipt no; order; order no
      purchase order; po; p.o; quote; quote no; page; pages; form; form no; version; rev; revision; schedule
      section; sections; article; clause; paragraph; chapter; part; line; box; item; items; table; figure
      serial; serial no; serial number; model; model no; part no; batch; lot; sku; tracking; shipment
      consignment; room; meter; meter no; meter number; reading; check; check no; check number; cheque
      cheque no; branch; BIC; bic; swift
      swift code; branch code; registered in england; registered in england no; registered no
      registered number; company number; company no; company registration; registration number; charity no
      charity number; vat; vat no; vat number; gst; hst; abn; acn; ein of employer; npi; clia; apn
      license plate; licence plate; number plate; plate; registration plate; vin; vehicle identification; isbn
      issn; doi; commission; commission no; cat no; catalog no; catalogue no; stock no; act; law; regulation
      regulations; code; statute; cfr; usc; u.s.c; notice; publication; pub; bulletin; edition; issue; report
      report no; report number; specimen; tax code; tax period; place of birth; birthplace; title number
      parcel; tariff; units; quantity; amount; total; balance; price; rate; score; score of; year; week
      number of; exemption; exempt payee; code of issuing state; date of issue; date of expiry; valid until
      issued; expires; expiry; date; dated; invoice date; statement date; due; due date; time; collected
      received; reported; period; country; nationality; sex; gender; status; department; occupation
      description; subject; employment code; province of employment; province; state
      """
    ),
  ]

  /// Those of other languages, which mean something else in English: *kind* asks for a child in German, and *lid* for a member in
  /// Dutch. They count where a page isn’t English.
  private static let elsewhere: [(Answer, String)] = [
    (
      .kind(.tax),
      """
      kimlik no; t.c kimlik no; tc kimlik no; vergi no; dowod osobisty; dowodem osobistym; numer dowodu; personnummer; fodselsnummer; henkilotunnus; NAM; steuernummer; steuer-id; steueridentifikationsnummer; steuerliche identifikationsnummer; idnr; id-nr
      identifikationsnummer; sozialversicherungsnummer; sozialversicherung; sv-nummer
      rentenversicherungsnummer; ahv; ahv-nr; versichertennummer; krankenversichertennummer; personalausweis
      ausweis; ausweisnummer; reisepass; pass-nr; passnummer; fuhrerschein; fuhrerscheinnummer
      aufenthaltstitel; steuer-nr; st.-nr; personalausweisnummer
      """
    ),
    (
      .kind(.tax),
      """
      securite sociale; numero de securite sociale; assurance sociale; numero assurance sociale; NIR; NAS
      numero fiscal; passeport; carte identite; piece identite; permis de conduire; titre de sejour
      carte de sejour; carte vitale
      """
    ),
    (
      .kind(.tax),
      """
      DNI; NIE; NIF; NSS; RFC; CURP; CPF; RG; seguridad social; pasaporte; permiso de conducir
      carne de conducir; cedula; codice fiscale; passaporto; carta identita; patente; BSN; burgerservicenummer
      paspoort; rijbewijs; rijksregister; PESEL; dowod; paszport; personnummer; CPR; contribuinte
      """
    ),
    (
      .kind(.number),
      """
      kundnr; kundnummer; kundenr; numer klienta; asiakasnumero; konto; kontonummer; konto-nr; kundennummer; kunden-nr; kundennr; mieternummer; mieter-nr
      mitgliedsnummer; mitglieds-nr; versicherungsnummer; versicherungs-nr; vertragsnummer; vertrags-nr
      vertragskonto; personalnummer; personal-nr; pers.-nr; matrikelnummer; matrikel-nr; patientennummer
      policennummer; depot; kartennummer; schadennummer; mandatsreferenz
      """
    ),
    (
      .kind(.number),
      """
      compte; numero de compte; carte bancaire; numero de client; numero client; allocataire
      numero allocataire; adherent; numero adherent; contrat; numero de contrat; police; numero de police
      matricule; numero employe; numero de compte de employeur
      """
    ),
    (
      .kind(.number),
      """
      cuenta; numero de cuenta; tarjeta; poliza; numero de cliente; conto; conto corrente; polizza
      carta di credito; rekening; rekeningnummer; klantnummer; polis; polisnummer; conta; cartao; apolice
      numero do cliente
      """
    ),
    (
      .reference,
      """
      numero de dossier; aktenzeichen; geschaftszeichen; zeichen
      vorgangsnummer; expediente; referencia; riferimento; pratica; kenmerk; processo
      """
    ),
    (
      .kind(.birth),
      """
      dogum tarihi; geburtsdatum; geb; geb.-datum; geboren; geboren am; geborene; geburtstag; geb. am; ne le; nee le; ne
      nee; ne en; date de naissance; naissance; fecha de nacimiento; nacido; nacida; nacido el; nacida el
      data di nascita; nato il; nata il; nato; nata; geboortedatum; geboren op; data de nascimento; nascido em
      nascida em; data urodzenia; fodelsedatum; fodselsdato
      """
    ),
    (
      .kind(.name),
      """
      kiraya veren; kiraci; adi soyadi; ad soyad; adi; soyadi; nachname; familienname; vorname; vornamen; geburtsname; vor- und nachname; vermieter; vermieterin
      mieter; mieterin; kaufer; kauferin; verkaufer; verkauferin; eigentumer; eigentumerin; kontoinhaber; kontoinhaberin; versicherter; versicherte; versicherungsnehmer
      versicherungsnehmerin; antragsteller; antragstellerin; arbeitnehmer; arbeitnehmerin; ansprechpartner
      ansprechpartnerin; sachbearbeiter; sachbearbeiterin; bearbeiter; bearbeiterin; ehegatte; ehepartner
      name des kindes; kinder; eltern; vater; mutter; erziehungsberechtigte; arzt; hausarzt; zeuge; zeugin
      unterschrift; unterzeichnet; inhaber; inhaberin; empfanger; absender; auftraggeber; z. hd; zu handen
      verkaufer; kaufer; eigentumer; bevollmachtigter; vertreten durch
      """
    ),
    (
      .kind(.name),
      """
      nom; prenom; prenoms; nom et prenom; nom de famille; nom usage; nom de naissance; nom de jeune fille
      titulaire; beneficiaire; signataire; signature de; suivi par; dossier suivi par; affaire suivie par
      interlocuteur; contact; proprietaire; proprietaires; locataire; locataires; bailleurs; vendeur; vendeurs; acquereur; acquereurs; bailleur; preneur; assure; assuree; souscripteur
      salarie; salariee; employe; personne a charge; personnes a charge; enfant; enfants; conjoint; conjointe
      medecin; medecin traitant; temoin; destinataire; expediteur; demandeur; copie; copie a; a attention de
      mere; pere; tuteur; gerant; etabli par
      """
    ),
    (
      .kind(.name),
      """
      inquilinos; senhorio; senhoria; senhorios; arrendatario; arrendataria; arrendador; arrendadora; vendedor; vendedora; vendedores
      comprador; compradora; compradores; fiador; fiadora; conduttore; conduttori; locatore; locatrice; venditore; acquirente
      verhuurder; verhuurders; huurder; huurders; koper; verkoper; nombre; nombres; apellido; apellidos; nombre y apellidos; titular; firma; firmado; inquilino; inquilina
      arrendador; arrendatario; propietario; asegurado; paciente; conyuge; hijos; testigo; nome; cognome
      nome e cognome; intestatario; firmatario; locatore; conduttore; assicurato; paziente; coniuge; testimone
      naam; achternaam; voornaam; voornamen; huurder; verhuurder; rekeninghouder; handtekening; getuige
      sobrenome; assinatura; imie; nazwisko
      """
    ),
    (
      .somebody,
      """
      kunde; kundin; mitglied; schuler; schulerin; student; studentin; patientin; versicherte person; client
      cliente; etudiant; etudiante; eleve; salarie; socio; socia; alumno; alumna; empleado; empleada; studente
      membre; employe; klant; lid; aluno; aluna; funcionario; utente
      """
    ),
    (
      .kind(.address),
      """
      adres; adresi; ikametgah; c.p; cp; cep; plz; codigo postal; code postal; cod postal; postleitzahl; anschrift; adresse; wohnanschrift; meldeadresse; wohnort; wohnhaft; wohnhaft in; strasse
      strasse und hausnummer; plz; plz ort; ort; domicile; adresse postale; domicilie; domiciliee
      domicilie au; demeurant; demeurant au; code postal; ville; lieu de residence; direccion; domicilio
      codigo postal; ciudad; poblacion; residente en; indirizzo; residenza; residente a; cap; citta; adres
      woonplaats; endereco; morada; adres zamieszkania
      """
    ),
    (
      .kind(.phone),
      """
      tfno; tlfn; tlf; telf; tel.; puh; tlf.nr; tfn; telefon; telefonnummer; handy; handynummer; mobil; mobilnummer; mobiltelefon; festnetz; rufnummer
      ruckfragen; telefax; rufen sie; telephone portable; portable; telephone fixe; gsm; telecopie; telefono
      movil; telefono movil; celular; cellulare; telefoon; telefone; telemovel; komorka
      """
    ),
    (
      .kind(.email),
      """
      courriel; adresse e-mail; adresse mail; correo; correo electronico; posta elettronica; e-mailadres
      """
    ),
    (
      .kind(.company),
      """
      firma; unternehmen; bankname; arbeitgeber; krankenkasse; versicherung; schule; societe; entreprise
      raison sociale; banque; nom de employeur; ecole; empresa; banco; azienda; banca; bedrijf; werkgever
      """
    ),
    (
      .bank,
      """
      blz; bankleitzahl; code banque; code guichet
      """
    ),
    (
      .nothing,
      """
      kira bedeli; depozito; tarih; tarihi; fakturanr; fakturanummer; ordernr; bankgiro; plusgiro; faktura; rechnung; rechnungsnummer; rechnungs-nr; rechnung nr; bestellung; bestellnummer; seite; seiten; formular
      vordruck; seriennummer; artikelnummer; artikel; zahler; zahlernummer; zahler-nr; zahlerstand
      ust-id; ust-idnr; ust-id-nr; umsatzsteuer; handelsregister; hrb; hra; wohnung nr; wohnung
      hausnummer; betrag; summe; datum; geburtsort; bescheid; absatz; abs; satz; stand; facture; facture no
      numero de facture; commande; page; formulaire; imprime; compteur; siret; siren; tva; rcs; ape
      loi; article; date; montant; lieu de naissance; revenu fiscal de reference
      poste; ligne; case; code; annexe; fax de service; factura; numero de factura; pedido; pagina; formulario
      contador; fecha; importe; lugar de nacimiento; cif; ley; articulo; fattura; ordine; partita iva
      luogo di nascita; data; legge; factuur; factuurnummer; bestelling; bladzijde; geboorteplaats; btw; kvk
      fatura; encomenda; nota fiscal; cnpj
      """
    ),
  ]

  /// *No.*, *Nr.*, *#*: what follows is the number of what stands before it.
  static let numberWords = WordKinds.words(
    "no nr num number numbers numero nummer n # id code no's nos nro nº n° № numéro nummern")

  private struct Phrase {
    let words: [String]
    let isLoud: Bool
    let answer: Answer
  }

  private static let ofEnglish = phrases(english)
  private static let ofAll = phrases(english + elsewhere)

  private static func phrases(_ table: [(Answer, String)]) -> [String: [Phrase]] {
    var phrases: [String: [Phrase]] = [:]
    for (answer, list) in table {
      for phrase in list.split(whereSeparator: { $0 == ";" || $0 == "\n" }) {
        let words = phrase.split(separator: " ").map { Token(String($0), in: .zero, line: 0) }.map {
          $0.plain.isEmpty ? $0.text : $0.small
        }
        guard let first = words.first else { continue }
        phrases[first, default: []].append(
          Phrase(words: words, isLoud: phrase.contains(where: \.isUppercase), answer: answer))
      }
    }
    // The longest first: *Place of birth* asks for something else than *Birth*. What is said first counts first.
    return phrases.mapValues { all in
      all.enumerated().sorted { ($1.element.words.count, $0.offset) < ($0.element.words.count, $1.offset) }.map(
        \.element)
    }
  }

  /// Everything among some tokens that asks for something, from the first to the last.
  ///
  /// - Parameter isEnglish: Whether the page is in English and nothing else.
  static func labels(in tokens: ArraySlice<Token>, isEnglish: Bool = false) -> [Label] {
    let phrases = isEnglish ? ofEnglish : ofAll
    var labels: [Label] = []
    var index = tokens.startIndex
    while index < tokens.endIndex {
      guard let label = label(at: index, in: tokens, phrases) else {
        index += 1
        continue
      }
      labels.append(label)
      index = label.tokens.upperBound
    }
    return labels
  }

  private static func label(at index: Int, in tokens: ArraySlice<Token>, _ phrases: [String: [Phrase]]) -> Label? {
    // *N° d'allocataire*
    func word(_ token: Token) -> String {
      let small = token.small
      let hasArticle = small.count > 3 && ["d'", "l'"].contains(where: small.hasPrefix)
      return hasArticle ? String(small.dropFirst(2)) : small
    }
    let small = word(tokens[index])
    if let found = phrases[small]?.first(where: { phrase in
      index + phrase.words.count <= tokens.endIndex
        && zip(phrase.words, tokens[index...]).allSatisfy { $0 == word($1) && (!phrase.isLoud || $1.isLoud) }
        && !tokens[index..<index + phrase.words.count - 1].contains { $0.isEnd && $0.back != "." }
    }) {
      var end = index + found.words.count
      var isNumbered = numberWords.contains(tokens[end - 1].small)
      // *Donor reference* asks for theirs, and *Our reference* doesn't.
      let isSomebody = [.somebody, .anybody].contains(found.answer)
      if end < tokens.endIndex, !tokens[end - 1].isEnd || tokens[end - 1].back == ".",
        numberWords.contains(tokens[end].small) || isSomebody && ["reference", "ref"].contains(tokens[end].small),
        !tokens[end].hasDigit
      {
        end += 1
        isNumbered = true
      }
      let answer = isNumbered && found.answer == .anybody ? .somebody : found.answer
      return Label(tokens: index..<end, answer: answer, isNumbered: isNumbered)
    }
    // *Zählerstandsnummer*: German makes one word of it.
    if small.count > 8, small.hasSuffix("nummer") || small.hasSuffix("-nr") {
      return Label(tokens: index..<index + 1, answer: .kind(.number), isNumbered: true)
    }
    return nil
  }
}
