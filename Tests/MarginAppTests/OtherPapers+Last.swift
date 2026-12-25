/// Names that no list knows, and papers in which hardly anything is private: a contract full of capitals, a manual, a menu.
extension OtherPapers {
  static let last: [(name: String, lines: [String])] = [
    (
      "Letter to somebody with a rare name",
      [
        "Dear {n:Xiadani},", "", "Thank you for lending me the tent. It rained for three days and we stayed dry.",
        "I will bring it back on Sunday. Is the evening all right?", "", "Love,", "{n:Ottoline}", "",
        "PS: {n:Zebedee} found your lamp under the seat of the car.",
      ]
    ),
    (
      "Terms of a service",
      [
        "MASTER SERVICES AGREEMENT", "",
        "This Agreement is made between Brightwater Cloud Inc. (the \"Provider\") and the Customer named in the Order Form.",
        "1. Definitions. \"Affiliate\" means any entity that controls a Party. \"Confidential Information\" has the meaning in",
        "Section 7. \"Service Level Agreement\" or \"SLA\" means Exhibit B.",
        "2. Fees. Customer will pay all Fees within thirty (30) days. Late amounts bear interest at 1.5% per month.",
        "3. Term. The Initial Term is 36 months from the Effective Date and renews for successive Renewal Terms.",
        "4. Data Protection. Provider complies with Regulation (EU) 2016/679 and the California Consumer Privacy Act.",
        "5. LIMITATION OF LIABILITY. IN NO EVENT WILL EITHER PARTY BE LIABLE FOR INDIRECT DAMAGES EXCEEDING USD 1,000,000.",
        "6. Governing Law. The laws of the State of Delaware govern this Agreement. Venue is New Castle County.", "",
        "BRIGHTWATER CLOUD INC.\tCUSTOMER", "By: {n:Nikhil Sarabhai}\tBy: ______________", "Title: VP Sales\tTitle:",
        "Date: Dec 1, 2026\tDate:",
      ]
    ),
    (
      "Manual of a washing machine",
      [
        "Lavanda 700 Series", "User Manual, Model WX-7204 EU", "", "Safety Information",
        "Read this manual before you use the appliance. Keep children away from the open door.", "",
        "Technical Data", "Voltage\t220-240 V, 50 Hz", "Power\t2,100 W", "Capacity\t7 kg",
        "Water pressure\t0.05-0.8 MPa", "Article no.\t204 417 7332", "",
        "Error Codes", "E10\tNo water. Open the tap.", "E20\tDrain blocked. Clean the filter.",
        "E40\tDoor open. Press Start again.", "",
        "Eco Cotton 40-60, Quick Wash 30, Wool, Delicates, Spin Only",
        "Energy label: EN 60456:2016. WEEE Directive 2012/19/EU.",
        "Made in Slovenia. Imported by Lavanda UK Ltd, Milton Keynes.",
        "Customer line 0808 157 0111, Monday to Friday 9 am to 5 pm",
      ]
    ),
    (
      "Menu and programme",
      [
        "Midsummer Supper", "Saturday 20 June, the Orangery, Hartwell Park", "", "Smoked Trout with Dill and Rye",
        "Roast Lamb, New Potatoes, Mint", "Eton Mess or Stilton with Oat Cakes", "", "Music by the Fairburn Quartet",
        "Haydn: String Quartet in C major, Op. 76 No. 3", "Dvořák: American Quartet", "",
        "Wine: Sancerre 2024, Rioja Reserva 2019",
        "Please tell {n:Philippa} by 12 June if you can't eat nuts: {p:01632 960 482}.", "Carriages at 11.",
      ]
    ),
    (
      "Polish statement",
      [
        "OŚWIADCZENIE", "",
        "Ja, niżej podpisana {n:Grażyna Wójcikowska}, zamieszkała w {a:Krakowie, ul. Dłużna 14/3, 30-000 Kraków},",
        "legitymująca się dowodem osobistym nr {t:ABC 000004}, PESEL {t:44051401350}, oświadczam, że otrzymałam klucze.",
        "",
        "Kraków, dnia 3 lutego 2026 r.", "", "{n:Grażyna Wójcikowska}",
        "Świadek: {n:Zdzisława Bąk}, tel. {p:+48 010 000 417}",
      ]
    ),
    (
      "Swedish invoice",
      [
        "Faktura", "Snickare Lindgren & Son AB", "Fakturanr 20417\tFakturadatum 2026-05-04", "Kundnr {k:1188042}", "",
        "{n:Gunnel Söderqvist}", "{a:Björkvägen 7}", "{a:749 99 Ekköping}", "",
        "Arbete, 6 tim\t3 900,00", "Material\t1 240,00", "Moms 25 %\t1 285,00", "Att betala\t6 425,00 kr", "",
        "Bankgiro 999-0418. Referens: {n:Folke Lindgren}, {p:070-174 06 17}",
        "Personnummer för ROT-avdrag: {t:19811218-9876}",
      ]
    ),
    (
      "Will of a farmer",
      [
        "I, {n:Thaddeus Wrigglesworth} of {a:Low Fold Farm, Askwick}, revoke all former wills.",
        "I leave my dog to {n:Zuleika Brathwaite}, my tools to my nephew {n:Corin}, and £500 to each of my godchildren.",
        "I leave the residue to my wife {n:Hepzibah}.",
        "", "Signed by {n:Thaddeus Wrigglesworth} in our presence:", "", "{n:Barnabas Tolliver}\t{n:Isolde Quarmby}",
        "{a:2 Mill Cottages, Askwick}\t{a:The Vicarage, Askwick}",
      ]
    ),
    (
      "Attendance list of a course",
      [
        "First Aid at Work, 3 and 4 March 2026, Room B", "", "\tMorning\tAfternoon\tSignature",
        "{n:Quillon Adeyemi}\tx\tx", "{n:Marisela Thornqvist}\tx\t", "{n:Bo Hjelmgaard}\tx\tx",
        "{n:Tamsin Okwuosa}\tx\tx", "{n:Ignacy Przybylski}\t\tx", "",
        "Trainer: {n:Verity Stonebridge}", "Certificates will be sent within 14 days.",
      ]
    ),
    (
      "Letter from a hospital in Quebec",
      [
        "Hôpital de la Rive-Nord", "Clinique externe, 450 555-0100", "", "{n:Madame Solveig Archambault-Lê}",
        "{a:1204, boul. des Érables, app. 8}", "{a:Terrebonne (Québec) J6W 9Z9}", "", "No de dossier : {k:88 41 77}",
        "NAM : {t:ARCS 8463 1217}", "",
        "Madame,", "",
        "Votre rendez-vous avec la {n:Dre Fatou Ndiaye} est fixé au mardi 9 juin à 10 h 40. Apportez votre carte d'assurance",
        "maladie et la liste de vos médicaments. Si vous ne pouvez pas venir, appelez {n:Ginette} au 450 555-0112.", "",
        "Le secrétariat",
      ]
    ),
    (
      "Company news",
      [
        "Third quarter at a glance", "",
        "Revenue grew 8% to $41.2 million. Orders in North America were strong, and Asia Pacific returned to growth.",
        "The new plant in Monterrey opened in August. Project Falcon is on schedule.", "",
        "Chief Executive {n:Marguerite Dufresne-Hall} said: \"We are pleased.\" Finance Director {n:Tobiah Renshaw} will retire in March.",
        "", "Key Figures\tQ3 2026\tQ3 2025", "Revenue\t41.2\t38.1", "Gross Margin\t34.0%\t33.1%",
        "Headcount\t1,204\t1,187",
        "", "Investor contact: {?:ir@example.com}. Follow us on LinkedIn and YouTube.",
      ]
    ),
  ]
}
