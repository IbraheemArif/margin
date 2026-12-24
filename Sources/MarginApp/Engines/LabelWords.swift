/// The words that forms, letters and contracts use beside their blanks and over their parts. They are written with capitals
/// like names and give nothing away. None of them has an accent here, because small differences don't count.
enum LabelWords {
  /// Used in labels and headings, and hardly anybody is called that.
  static let certain = english.union(elsewhere)

  /// The usual ones of an English document.
  static let english = words(
    """
    absence academic acceptance access accident accommodation accompanying account accountant accounting
    accounts acknowledgement acknowledgment action activity addendum additional address addresses adjustment
    administration administrative administrator admission adult adults advance adviser advisor affidavit age
    agency agent agreement agreements allergies allergy allowance alternative am amended amendment amendments
    amount amounts animal animals annex annual annually answer answers apartment appeal appendix appliance
    appliances applicable applicant applicants application applications applied applying appointment appraisal
    approval approved appt apr apt area arrears arrival article articles assessment asset assets assignment
    assistance assistant associate associated association attached attachment attachments attendance attention
    attorney auditor aug author authorisation authority authorization authorized automatic av available ave
    average award background balance banking bankruptcy basic bathroom bc bedroom bedrooms beginning
    beneficiaries beneficiary benefit benefits bic billing birth birthday blood blvd board body bonus booking
    bookings borrower breach breakdown brokerage budget building buildings business buyer calculation calendar
    cancellation capacity cardholder cards care carrier cases cat category cause caution cellphone census centre
    certificate certificates certification certified change changes chapter charge charges check checked
    checklist cheque childcare children choice citizen citizenship city civil claim claimant claims class
    classification clause clauses clearance client clients clinic clinical closing cm co code codes collateral
    collection college colour column comments commercial commission commitment committee common communication
    community company compensation competition complaint complaints complete completed completion compliance
    condition conditions conduct conference confidential confidentiality confirmation confirmed consent
    consideration construction consultant consultation consumer contact contacts content contents contract
    contractor contracts contribution contributions control conviction convictions copies copy corp corporation
    correspondence cost costs council country county course courses cover coverage created credit creditor
    creditors criminal currency current custody customer customers daily damage damages data date dated dates
    daughter days debit debt debtor debts dec deceased december decision declaration deduction deductions deed
    default defendant definition definitions degree delivery demand dental department departure dependant
    dependants dependent dependents deposit deposits depot description destination detail details diagnosis diet
    difference digits direct direction directions director directory disability disabled disclaimer disclosure
    disclosures discount dispute distribution district division divorced dob doctor document documentation
    documents domestic donation donor draft drivers driving due duplicate duration duties duty earnings economic
    education effective eight ein electric electrical electricity electronic eligibility eligible email
    emergency employee employees employer employers employment enclosed enclosure enclosures end ending
    enquiries enrollment enrolment entry environment environmental equipment establishment estate estimate
    estimated ethnicity eu evaluation event events evidence exam examination examiner exceptions exclusions
    executive exemption exhibit exhibits exp expenditure expense expenses experience expiration expiry
    explanation extension external extra eye facilities facility facts failure family fathers fax features feb
    february federal fee feedback fees female fi figure figures file filing final finance finances financial
    finding findings fire first five fixed fixtures flat floor following food foreign forename form former forms
    forward four frequency friday from ft fuel full funding funds furnishings furniture further future garage
    garbage gas gender general given goods government graduation group gst guarantee guarantor guardian guests
    guidance guide guidelines handbook handling hazard heading health hearing heating height help high history
    hold holders holiday holidays homeowner hospital hotel hour hourly hours household housing hr hst
    husband iban id identification identity immigration immunization important improvement inc incident income
    incomplete increase indemnity index individual industry information initial initials injury inquiries
    inspection inspector institution instruction instructions instructor instrument insurance insured insurer
    interest internal international internet interview introduction inventory investigation investment
    investments invoice invoices issue issued issuer issues item itemised itemized items january joint journal
    judgement judgment jul july jurisdiction kg kin label laboratory labour landlord landlords language
    languages large last late laundry lawyer lawyers lb learning lease leases leave left legal lender length
    lessee lessor letter letters level levels liabilities liability licence license licensed licensee licensing
    licensor lien life limit limitation limitations limited line lines list listing living llc loan loans local
    location log login loss losses ltd maiden mailing main maintenance male management manager managers
    mandatory manual manufacturer march margin marital marketing marriage married material materials maternal
    matter maximum meal meals means measurement measurements mediation medical medication medications medicine
    meeting member members membership memorandum mental message meter method middle military minimum minors
    minutes miscellaneous missing mm mob mobile model modification monday month monthly months mortgage mother
    mothers motor moving municipal name named names national nationality nature net new next nhs night nine no
    noise nominee none normal note notes notice notices notification nov november nr number numbers nursing
    nutrition object objective objectives obligation obligations occupancy occupant occupants occupation
    occupational oct october offence offense offer office officer official old one online opening operating
    operation operations operator opinion option optional options order orders organisation organization origin
    original other others outcome outstanding overall overdraft overdue overtime overview owed owner owners
    ownership oz package paid paragraph paragraphs parents parking part partial participant participants
    parties partner partners partnership parts party passenger passengers passport password past patient
    patients pay payable payee payer paying payment payments payroll penalties penalty pending pension people
    percent percentage performance period periods permanent permission permissions permit person personal
    personnel persons pet pets ph pharmacy phone photo photograph physical physician picture pin plaintiff plan
    planning plans plate plc pm po points police policies policy population position possession postal postcode
    practice practitioner preferred preliminary premises premium preparation prepared preparer prescription
    present presenting previous primary principal print printed priority privacy private problem problems
    procedure procedures proceedings process processing product products profession professional profile program
    programme progress project promissory promotion proof properties property proposal proposed protection
    provider providers province provision provisions pst pub public publication purchase purchaser purpose
    purposes qr qualification qualifications quality quantity quarter quarterly question questionnaire questions
    quotation quote rate rates rating rd reading reason reasons receipt receipts receivable received recipient
    recipients recommendation recommendations record records recovery redundancy ref reference references
    referral referred refund refunds refusal region regional register registered registrar registration regular
    regulation regulations reimbursement relationship relative relatives release relevant religion remaining
    remarks reminder remittance removal renewal rent rental renter renters repair repairs repayment replacement
    reply report reporting reports representative request requested requests required requirement requirements
    research reservation reserve residence residency resident residential residents resignation resolution
    resources respiratory respondent response responsibilities responsibility result results retirement return
    returned returns rev revenue review revised revision right rights risk risks room rooms route routine rules
    salary salutation saturday savings schedule scheduled scheme school scope score screening search season seat
    second secondary section sections security select seller semester sep separated separation sept september
    serial series services session settlement seven sex share shares sheet shipment shipping sibling side sign
    signatory signature signatures signed signing sin single site situation six size skills smoking social
    society software solicitor source space spare special specialist specific specification specifications sponsor
    spouse sq ssn st staff stage standard standing start state statement statements states status statutory step
    steps storage student students subject submission submitted subscription subsidy subtotal suitable suite sum
    summary sunday supervisor supplement supplementaries supplementary supplier suppliers supplies supply
    support surcharge surgery surname survey suspension symptoms system table taken task tasks tax taxable
    taxation taxes tba tbd teacher team technical tel telephone temperature template temporary ten tenancy
    tenant tenants term termination terms test testament testing tests third three thursday ticket time times
    title today total totals tracking trade training transaction transactions transfer transfers transit
    translation transport transportation travel traveler traveller treatment trial trust trustee tuesday tuition
    tv two type types uk undersigned unemployment union unit united units university update updated urgent us
    usage use used user utilities utility vacancy vacation vaccination vaccinations validity valuation value
    values variation vat vehicle vehicles vendor venue verification version victim visa visit visitor visitors
    visits void volume volunteer voucher wage wages waiver warning warranties warranty waste website wednesday
    week weekend weekly weight welfare wi widowed wife withdrawal withholding witness witnesses work
    worker workers working workplace worksheet writing year yearly years yes zip zone
    """)

  /// Many forms have two languages. These are the most usual ones in French, German and Spanish.
  static let elsewhere = words(
    """
    adresse agosto alquiler anlage annee anschrift antrag antragsteller aout apellido apellidos appartement
    arbeitgeber assurance attn avril bancaire bemerkungen bescheid beruf betrag cellulaire ciudad codigo compte conduire
    contrat contrato courriel cuenta damen datum decembre demande demandeur dezember diciembre direccion employeur
    enero entreprise etat facture familienname familienstand febrero februar fecha fevrier firma formulaire geburtsdatum
    geburtsort gesamt gesamtbetrag geschlecht hausnummer hd herren heure importe inquilino ja januar janvier jour
    juillet juin juli juni junio kaution konto kontonummer l'attention leistung lieu locataire l’attention marz marzo
    mayo miete mieter mietvertrag mois montant mutter nachname nacimiento naissance nationalite nein no nom nombre non
    noviembre numero objet octobre octubre oktober ort oui pagina pais passeport pays permis personnels plz
    postleitzahl prenom propietario proprietaire rechnung rechnungsnummer remarques renseignements rue seite
    septembre septiembre sexe si societe staatsangehorigkeit steuernummer strasse straße telefon telefonnummer
    telefono telephone titre unterschrift vater vermieter versicherung vertrag ville vorname zeit zhd
    """)

  /// Used in labels, and people are called that as well: *Bill*, *Page*, *Church*. What stands with them decides.
  static let either = words(
    """
    april art august bank best bill bishop black block blue bond box branch brand brown card case cash chance
    child christian church court day dean delta driver early east english field fields flood french garden good grace
    grant gray green gross ground guest guy head holder home honour house jan job judge jun june junior justice key keys
    kitchen land lane law light lock locks long low mai mail major mar mark marks may merit minor north nurse
    page pages parcel parent park place point post power price prices prior race range red rich road rule sale sales sample
    seal self service short small south speed star stay sterling stock street summer town water weeks west white will
    winter worth
    """)

  /// They join the words of a label or a sentence, and say nothing.
  static let joining = words(
    """
    a about above according after against all also am an and any are as at be been before being below between both
    but by can could did do does during each either every for further had has have he her here hers him his how i if
    in into is it its just me more most must my neither nor not of off on once one only or our ours out over per
    please same shall she should since so some such than that the their theirs them then there these they this those
    through to too two under until up upon us very was we were what when where whether which while who whom whose why
    with within without would you your yours
    das dem der des die ein eine einer est ihr ihre ihren ihrer im ist les mein meine sehr sie und une unser unsere wir
    """)

  private static func words(_ list: String) -> Set<String> {
    Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
