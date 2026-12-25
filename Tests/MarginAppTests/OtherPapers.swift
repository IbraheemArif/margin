/// Short papers from other countries and offices than those in `Tests/Papers`, as lines of text. They were written before the
/// finder had seen them. What is private is marked with its kind, `{n:…}` for a name, and everything else must stay. What
/// begins off isn't marked, and `{?:…}` is something about which reasonable people disagree. Nobody in them exists.
enum OtherPapers {
  static let all: [(name: String, lines: [String])] = [
    (
      "American medical bill",
      [
        "Mill Creek Regional Hospital", "{?:PO Box 2210, Cedar Hollow, IA 50699}", "Billing questions: 1-866-155-0133",
        "",
        "{n:MARGARET T HOLLINGSWORTH}", "{a:4120 N Linden Ave Apt 7}", "{a:Cedar Hollow, IA 50699-2214}", "",
        "Patient\tGuarantor\tAccount number", "{n:Margaret Hollingsworth}\t{n:Dennis Hollingsworth}\t{k:88-204417-3}",
        "",
        "Date of birth: {b:11/02/1961}", "Medical record no. {k:4408812}", "Insurance: Blue Prairie Health Plan",
        "Member ID {k:XEH 903 118 244}", "",
        "Date\tDescription\tCharges\tYou owe", "09/14/2026\tEmergency visit, level 3\t$1,204.00\t$150.00",
        "09/14/2026\tX-ray, left wrist\t$318.00\t$31.80", "", "Seen by {n:Dr. Anil Deshmukh}, attending physician",
        "If your insurance has changed, call {n:Tamika} in our office at (319) 555-0142.",
        "Pay by check no later than October 30. Write your account number on the check.",
        "Form UB-04, Rev. 2/2025. Page 1 of 1",
      ]
    ),
    (
      "British council letter",
      [
        "Wrenbridge City Council", "Council Tax, Civic Centre, {?:Wrenbridge WR3 9QQ}", "Tel 0808 157 0100", "",
        "{n:Mr Gareth Pritchard}", "{a:Bryn Awel}", "{a:12 Chapel Street}", "{a:Wrenbridge}", "{a:WR5 9XX}", "",
        "Our ref: {k:CT/80441276}", "3 November 2026", "", "Dear {n:Mr Pritchard}", "",
        "Council Tax 2026 to 2027", "Account number {k:8044127 6}", "",
        "Thank you for telling us that your mother, {n:Mrs Eluned Pritchard}, moved in on 1 October. The discount for one",
        "adult ends on that day. {n:Mrs Pritchard} may be able to get a reduction. She needs her National Insurance number",
        "{t:QQ 34 56 78 B} and the letter from her pension.", "",
        "Your payments are taken by Direct Debit from the account ending {?:0092} on the 1st of each month.", "",
        "Yours sincerely", "", "{n:Sunita Raval}", "Council Tax Officer", "Direct line {p:01632 960 214}",
        "Section 11 of the Local Government Finance Act 1992 applies.",
      ]
    ),
    (
      "Canadian rental application",
      [
        "RENTAL APPLICATION", "Ontario, Form 410", "",
        "Applicant's full name\tDate of birth", "{n:Jocelyn Abara-Finch}\t{b:1993-08-17}", "",
        "Social insurance number (optional)\tDriver's licence no.", "{t:000 000 000}\t{t:A0000-40709-39905}", "",
        "Present address", "{a:88 Wexley St E, Unit 1204, Toronto ON M4Y 9Z9}", "",
        "Phone\tEmail", "{p:416-555-0177}\t{e:jocelyn.af@example.com}", "",
        "Present landlord\tPhone", "{n:Harpreet Gill}\t{p:(647) 555-0120}", "",
        "Employer\tPosition\tIncome", "Northgate Dental\tHygienist\t$71,500", "",
        "Name of person to live with you: {n:Marcus Finch}", "Pets: one cat", "Make of car: Honda Fit", "",
        "I agree that the landlord may check what I have written.", "",
        "{n:J. Abara-Finch}\t12 June 2026", "Signature\tDate",
      ]
    ),
    (
      "German doctor's letter",
      [
        "Praxis am Stadtpark", "{n:Dr. med. Renate Vollmer}, Fachärztin für Innere Medizin",
        "{?:Parkstraße 11, 35999 Wendetal}", "Telefon 089 9999 8147", "",
        "Herrn", "{n:Dieter Hagenbeck}", "{a:Sonnenweg 4a}", "{a:35998 Wendetal}", "", "Wendetal, den 14.05.2026", "",
        "Patient: {n:Hagenbeck, Dieter}, geb. {b:03.02.1957}, Versichertennummer {t:A123456780}", "",
        "Sehr geehrter Herr Kollege,", "",
        "vielen Dank für die Überweisung von {n:Herrn Hagenbeck}, der am 12. Mai bei uns war. Seine Frau {n:Ilse} hat ihn",
        "begleitet. Diagnosen: Bluthochdruck, Diabetes Typ 2. Das EKG war ohne Befund. Der Blutdruck lag bei 150 zu 90.",
        "Ich empfehle Ramipril 5 mg am Morgen und eine Kontrolle in drei Monaten.", "",
        "Mit freundlichen kollegialen Grüßen", "", "{n:Renate Vollmer}",
      ]
    ),
    (
      "French electricity bill",
      [
        "Lumière du Rhône", "Service clients : 01 99 00 01 70 (appel gratuit)", "",
        "{n:M. ou Mme Thierry Vasseur}", "{a:17 rue des Tilleuls}", "{a:69999 Lyon}", "",
        "Facture n° 2026-884120 du 6 novembre 2026", "Votre numéro de client : {k:6 004 118 209}",
        "Point de livraison : {?:99 432 118 904 557}", "",
        "Titulaire du contrat\t{n:Vasseur Thierry}", "Lieu de consommation\t{a:17 rue des Tilleuls 69999 Lyon}", "",
        "Électricité, 412 kWh\t98,40 €", "Abonnement\t12,60 €", "Total TTC\t111,00 €", "",
        "Le montant sera prélevé le 21 novembre sur votre compte {k:FR14 2004 1010 0505 0001 3M02 606}.",
        "En cas de coupure, appelez le 01 99 00 50 69. Pour toute question, demandez {n:Mme Aubertin}.",
        "Lumière du Rhône SA au capital de 3 000 000 €, RCS Lyon 000 000 000",
      ]
    ),
    (
      "Spanish lease",
      [
        "CONTRATO DE ARRENDAMIENTO DE VIVIENDA", "", "En Valencia, a 1 de septiembre de 2026", "", "REUNIDOS", "",
        "De una parte, {n:Dña. Remedios Ibáñez Cortell}, con DNI {t:00000000T} y domicilio en {a:calle Almendral 14, 3º B, 46999}",
        "{a:Valencia}, en adelante la arrendadora.", "",
        "De otra parte, {n:D. Álvaro Quintero Salas}, con NIE {t:X0000000T}, teléfono {p:992 345 679}, en adelante el",
        "arrendatario.", "", "Primera. La arrendadora alquila la vivienda de la {a:avenida del Molino 201, 5º}.",
        "Segunda. La renta es de 850 euros al mes, en la cuenta {k:ES91 2100 0418 4502 0005 1332}.",
        "Tercera. El {n:Sr. Quintero} entrega dos meses de fianza según la Ley 29/1994.", "",
        "La arrendadora\tEl arrendatario", "{n:Remedios Ibáñez}\t{n:Álvaro Quintero}",
      ]
    ),
    (
      "Dutch letter",
      [
        "Gemeente Oosterdam", "{?:Postbus 100, 3999 AA Oosterdam}", "", "{n:Mevrouw S. van der Linden}",
        "{a:Kerkstraat 28}",
        "{a:3997 BD Oosterdam}", "", "Onderwerp: uw aanvraag van 2 maart 2026", "Zaaknummer: {k:2026-0048812}",
        "Burgerservicenummer {t:000000011}", "", "Geachte {n:mevrouw Van der Linden},", "",
        "Wij hebben uw aanvraag ontvangen. {n:Joost Hendriks} neemt contact met u op via {p:06 92345678}.", "",
        "Met vriendelijke groet,", "", "{n:Annemiek de Vries}", "Afdeling Vergunningen",
      ]
    ),
    (
      "Mails",
      [
        "From: {n:Rebecca Lindholm} <{e:becky.lindholm@example.com}>",
        "To: {n:Omari Whitfield} <{e:omari.w@example.org}>",
        "Cc: {e:hr@example.com}", "Sent: Monday, March 2, 2026 9:14 AM", "Subject: Re: Start date", "",
        "Hi {n:Omari},", "",
        "Great news. {n:Priscilla Vance} signed your contract on Friday. Can you start on Monday, 16 March?",
        "Please send me a photo of your passport and your address before then. My cell is {p:(206) 555-0118}.", "",
        "Best regards,", "{n:Becky}", "", "{n:Rebecca Lindholm}", "People Operations, Tidewater Analytics Inc.", "",
        "On Fri, Feb 27, 2026 at 4:02 PM {n:Omari Whitfield} wrote:",
        "> Thanks {n:Becky}! I live at {a:2207 Fairholm Ave N,}",
        "> {a:Seattle, WA 98999}. My passport number is {t:C01X00T47}.", "> Talk soon, {n:Omari}",
      ]
    ),
    (
      "Police report",
      [
        "BEXLEY COUNTY SHERIFF'S OFFICE", "INCIDENT REPORT", "",
        "Report no.\tDate\tOfficer", "26-004417\t04/18/2026 22:40\t{n:Dep. R. Castellano}", "",
        "Victim\tDOB\tPhone", "{n:WHITAKER, LEONARD JAMES}\t{b:02/11/1948}\t{p:606-555-0137}", "",
        "Witness\tAddress", "{n:Bernadette Whitaker}\t{a:311 Poplar Hollow Rd, Bexley, KY 40399}", "",
        "Narrative",
        "I spoke with {n:Mr. Whitaker} at his home. He said that a white Ford pickup hit his mailbox and drove",
        "off toward Main Street. His neighbor {n:Curtis Boggs} saw the plate, 000 KXR. {n:Boggs} said the driver was a",
        "young man in a green cap. No injuries. Photos were taken. Case open.",
      ]
    ),
    (
      "Minutes of owners",
      [
        "Lakeview Terrace Owners' Association", "Minutes, annual meeting, January 14, 2027", "",
        "Present: {n:Harriet Osei}, president; {n:Victor Lindqvist}, treasurer; {n:Paula Navarro}; {n:Sam Teague}", "",
        "1. {n:Victor} reported that the reserve fund stands at $48,210.55.",
        "2. The roof of Building B leaks. Summit Roofing will repair it in spring.",
        "3. {n:Ms. Navarro} asked that dogs be kept on a leash in Willow Park. All agreed.",
        "4. Unit 12 (the {n:Teagues}) may build a fence.", "",
        "The next meeting is on April 8 in the lobby.", "", "{n:H. Osei}",
      ]
    ),
    (
      "Bank movements in Britain",
      [
        "Your account {k:20 88 14 63} at Harbour & Vale Bank, sort code 00-00-00", "",
        "Date\tDetails\tOut\tIn",
        "02 Mar\tFaster payment {n:L MCALLISTER}\t40.00", "03 Mar\tTESCO STORES 2291\t23.17",
        "04 Mar\tSalary BRIGHTWELL LTD\t\t2,104.66", "05 Mar\tTransfer to {n:Niamh Doyle}\t150.00",
        "06 Mar\tCOSTA COFFEE LEEDS\t3.95", "09 Mar\tDirect Debit THAMES WATER\t38.50",
        "10 Mar\tStanding order {n:MR P OYELARAN}\t625.00", "12 Mar\tGREGGS PLC\t4.10", "",
        "Balance on 12 March 2027: £1,882.11", "Call us on 0808 157 0101 if you don't recognise a payment.",
      ]
    ),
    (
      "Reference from an employer",
      [
        "To whom it may concern", "",
        "{n:Khadija Benali} worked for Orchard Lane Nursery from 4 January 2021 to 30 June 2026. She looked after children",
        "of two and three years. Parents trusted her at once, and the children loved her. {n:Khadija} is patient, punctual and",
        "never out of ideas. I would be glad to have {n:Ms Benali} back.", "",
        "You can reach me at {p:01632 960 877} or {e:f.osborne@example.org}.", "", "{n:Fiona Osborne}", "Manager",
      ]
    ),
    (
      "Italian letter",
      [
        "Condominio Le Magnolie", "Amministratore: {n:Rag. Ettore Bassani}", "{?:Via Garibaldi 8, 20999 Milano}", "",
        "{n:Gent.ma Sig.ra Lucrezia Fontana}", "{a:Via dei Mille 23}", "{a:20998 Milano}", "",
        "Milano, 9 febbraio 2026", "",
        "Oggetto: spese condominiali 2025", "", "Gentile {n:Signora Fontana},", "",
        "Le comunico che la Sua quota è di 1.240,00 euro. Codice fiscale: {t:FNTLRZ80A41F205X}. Può pagare sul conto",
        "{k:IT60 X054 2811 1010 0000 0123 456} entro il 31 marzo 2026.", "", "Cordiali saluti", "",
        "{n:Ettore Bassani}",
      ]
    ),
  ]
}
