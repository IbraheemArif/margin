import Foundation

// What the words at a line to sign are about. `House Rules` and `Nora Ellis` look alike, and only the words themselves say
// which of them is somebody's name.

extension Signatory {
  /// Whether a text is somebody's name and can hardly be anything else: `Nora Ellis`, `Ana de la Cruz`, `N. Ellis`. One word
  /// that forms are made of is enough against it: `House Rules`, `Account Holder`, `Block Capitals`.
  static func isName(_ text: String) -> Bool {
    // `Julia Child` is one all the same.
    isPerson(text)
      && !words(of: text).contains { isOfForms($0) || ordinals[$0] != nil || isSomebody($0) && $0 != "child" }
  }

  /// Whether a word says what a paper is about, or what goes on it.
  static func isOfForms(_ word: String) -> Bool { has(word, in: ofForms) }

  /// Whether a word says what somebody is: `tenant`, `holder`, `physician`.
  static func isSomebody(_ word: String) -> Bool {
    has(word, in: somebody) || parties.contains(singular(word)) || isAnother.contains(word) && word.count > 2
      || word != "workshop" && isRole(word)
  }

  /// `School signature` beside `Parent’s signature` is somebody else's as well.
  static func isOrganisation(_ word: String) -> Bool {
    [
      "company", "school", "bank", "club", "council", "hospital", "clinic", "agency", "church", "university", "college",
      "authority", "organisation", "organization", "business", "department", "association", "schule", "verein", "ecole",
      "empresa", "azienda", "scuola",
    ].contains(word)
  }

  /// Whether a word speaks to whoever has the paper before them.
  static func isYou(_ word: String) -> Bool { you.contains(word) }

  /// Plain words, those with a hyphen in their parts.
  static func words(of text: String) -> [String] { Asking.plain(text).split { !$0.isLetter }.map(String.init) }

  /// Also in the plural.
  private static func has(_ word: String, in list: Set<String>) -> Bool {
    // `Nora Banks` is no bank.
    list.contains(word)
      || word.count > 4 && word != "banks" && word.hasSuffix("s") && list.contains(String(word.dropLast()))
  }

  private static func list(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }

  private static let you = list(
    "your yours my ihre ihr eigenhandige votre vos tu su sua seu uw jouw din deres twoj panstwa")

  /// Words that are often a name as well aren't in it, such as `Price`, `Page`, `Grant`, `Block` or `Loan`: `Nora Price` is
  /// somebody, and beside such a word there is mostly another one that says it.
  private static let ofForms = list(
    """
    account acceptance access accident acknowledgement acknowledgment action activity addendum additional address
    admission advance advice age agreed agreement aid allergy allergies amendment amount annex annual appendix
    application appointment approval approved arrangement arrival assessment asset assignment attachment attendance
    attestation authorisation authorization authority authorities authorised authorized availability award
    background balance basic benefit billing birth blood boarding booking building business cancellation capital
    capitals care category certificate certification change charge check checklist claim class clause clearance
    clearly code collection comment commission communication company complaint complete completed completion
    compliance condition conditions confidentiality confirmation conduct consent contact content contract
    contribution copy council course cover covenant credit criminal current custody customs damage data date dated
    debit declaration deed default delivery dental department departure deposit description detail details diet
    dietary digital direct disclaimer disclosure discharge discount dispute document donation draft duty duties
    education electronic eligibility emergency employment enclosure enrolment enrollment entry equipment estimate
    event evidence exam examination exclusion execution exemption exhibit expense expiry extension extra facility
    family fee filming final finance financial fitness food form full fund funding further general gift goods grade
    group guarantee guidance guideline handbook handover handling health height history hours identification
    identity image income indemnity information initial initials ink inspection instruction insurance interest
    internal interview introduction inventory invoice item job journey language learning leave legal lesson letters
    level liability licence license limitation list location log lunch mailing maintenance mandate manual map
    marketing material medical medication medicine meeting membership memorandum method minutes mobile month monthly
    mortgage name names national nationality non nondisclosure note notes notice notification number nutrition
    objection obligation occupation offer office official online operation option optional order other outcome
    outing overtime overview ownership package parental part particulars passport payment payroll pension
    performance period permission permit personal phone photo photograph photography picture plan planning policy
    position possession postal practice precaution preference premium prescription present preview previous primary
    print printed prior privacy private procedure processing product programme program progress project promise
    proof property proposal protection provision publication publicity purchase purpose qualification quality
    quantity question questionnaire quotation quote rate reason receipt received recommendation record recording
    recovery reference referral refund refusal registration regulation relation relationship release remark removal
    renewal rent rental repair repayment report request requirement research reservation residence residential
    resolution responsibility result return review right rights risk risks rules safeguarding safety salary schedule
    school scope screening section security select self service settlement shift shipping sick signature signatures
    signed signing site social special sport sports stamp standard statement status step storage subject submission
    subscription summary supervision supply support supplementary surgery survey swimming system tax team technical
    telephone tenancy term terms termination test testing time timesheet title today total training transaction
    transfer transport travel treatment trial trip type undertaking understanding unit update usage use vacation
    vaccination vacancy valid valuation value variation vehicle verification version video visa visit voucher wage
    waiver warranty warning website week weekly welfare withdrawal work working write written year yearly
    acknowledge accept agree certify confirm declare press please sign tick here below above only your you thank
    thanks up out off road avenue street and or angaben anlage anmeldung anschrift antrag auftrag ausweis bank
    bankverbindung bedingungen belehrung bemerkung bemerkungen bestatigung blockbuchstaben blockschrift daten
    datenschutz datum druckbuchstaben druckschrift einwilligung einverstandnis einverstandniserklarung
    einzugsermachtigung erklarung firma firmenstempel formular gebuhr gesundheit hausordnung hinweis kenntnisnahme
    konto kontodaten kundigung lastschrift lastschriftmandat leistung mandat miete mietvertrag nachweis ordnung ort
    protokoll quittung rechnung schaden schweigepflicht stempel ubergabe uberweisung unterlagen unterschrift
    vereinbarung verpflichtung versicherung vertrag vollmacht widerruf widerrufsbelehrung zahlung zustimmung accord
    adhesion adresse annexe approuve assurance autorisation bancaire bancaires cachet capitales charte compte
    consentement contrat convention coordonnees demande droit fiche formulaire generales generaux inscription
    interieur lettres lieu majuscules mention mentions nom objet obligatoire paiement parentale personnelles pouvoir
    precedee prelevement prenom procuration qualite reception recu reglement renseignements sortie tampon acuerdo
    apellidos autorizacion aviso condiciones conformidad consentimiento contrato cuenta datos declaracion direccion
    domicilio fecha formulario imagen informacion informado legales letra lugar mayusculas molde nombre normas pago
    permiso personales privacidad proteccion reglamento sello solicitud autorizzazione cognome condizioni consenso
    contratto dichiarazione generali indirizzo informativa informato luogo modulo nome pagamento personali privata
    regolamento scrittura stampatello timbro trattamento adres akkoord blokletters gegevens handtekening huisregels
    machtiging naam overeenkomst persoonsgegevens plaats toestemming verklaring voorwaarden assinatura autorizacao
    carimbo condicoes consentimento conta dados declaracao imagem legivel local regulamento termo czytelny danych
    imie miejscowosc nazwisko oswiadczenie pieczec podpis regulamin umowa zgoda
    """)

  /// Beside those in the lists of parties and of posts.
  private static let somebody = list(
    """
    holder user payer payor payee captain coach coordinator administrator admin adviser advisor assistant associate
    accountholder keyholder policyholder shareholder stockholder stakeholder licenceholder leaseholder freeholder
    keeper householder breadwinner taxpayer filer preparer partner spouse cohabitee kin relative sibling son
    daughter brother sister grandparent grandmother grandfather stepparent friend neighbour neighbor roommate
    flatmate person people individual party signer signee signatory undersigned broker clerk registrar notary
    consultant counsellor counselor therapist nurse midwife surgeon dentist practitioner clinician specialist
    pharmacist psychologist psychiatrist paramedic hygienist optician vet veterinarian interpreter translator
    interviewer interviewee investigator researcher operator handler organiser organizer instructor tutor lecturer
    governor councillor chaplain vicar magistrate lodger sublessee sublessor undertenant investor obligor obligee
    surety administratrix executrix personnel carrier shipper consignee consignor courier pilot crew installer
    electrician plumber builder surveyor bookkeeper receptionist secretary photographer videographer athlete player
    swimmer runner climber camper scout scholar graduate mentor mentee chaperone escort babysitter childminder nanny
    occupier dealer distributor wholesaler retailer visitor attendee delegate proxy barrister counsel inmate
    complainant respondent petitioner plaintiff defendant appellant deponent testator testatrix settlor transferor
    transferee staff colleague worker labourer freelancer intern trainee nominee nominator proposer seconder referee
    sponsor trustee underwriter assessor adjuster appraiser superintendent warden housekeeper concierge resident
    beekeeper landowner arzt arztin zahnarzt arbeitnehmervertreter ausfuller beamter begleitperson berater beraterin
    betreuer betreuerin bearbeiter bevollmachtigter eigentumerin gesellschafter halter halterin inhaberin
    kontoinhaber kontoinhaberin kontobevollmachtigter kursleiter lehrer lehrerin makler maklerin mitglied notar
    patient personensorgeberechtigte pfleger schuler schulerin sorgeberechtigte sorgeberechtigter steuerpflichtiger
    unterzeichner versicherungsnehmer versicherter vertreter vertreterin zahlungspflichtiger zeugen adherent agent
    assure avocat beneficiaire conjoint conjointe contribuable eleve enseignant epouse epoux etudiant gestionnaire
    intervenant medecin membre notaire parent personne praticien responsable salarie stagiaire titulaire tuteur
    abogado alumno agente arrendataria asegurado autorizado beneficiario conyuge interesado medico notario
    participante profesor representante solicitante socio titular tutora assicurato coniuge delegato dichiarante
    genitore genitori intestatario notaio partecipante paziente rappresentante responsabile richiedente studente
    titolare aanvrager arts deelnemer gemachtigde leerling leraar makelaar ouder rekeninghouder vertegenwoordiger
    voogd aluno conjuge encarregado requerente responsavel dyrektor klient kupujacego najemcy opiekun opiekuna
    rodzic rodzica sprzedawca sprzedawcy uczestnik uczestnika wnioskodawca wnioskodawcy wynajmujacego public
    performer innkeeper mechanic requester requestor reader receiver reviewer approver verifier trader musician
    prestataire abonne delegante delegado vuokranantaja vuokralainen ostaja myyja berbeado berlo elado vevo
    uzyczajacy bioracy zleceniodawca zleceniobiorca uurileandja uurnik salgsagent kjoper selger utleier leietaker
    kober saelger
    """)
}
