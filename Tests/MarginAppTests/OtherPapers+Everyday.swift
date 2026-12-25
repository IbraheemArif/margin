/// Papers that lie in every drawer: a résumé, a delivery note, a membership card, the list of a school trip.
extension OtherPapers {
  static let everyday: [(name: String, lines: [String])] = [
    (
      "Resume in two columns",
      [
        "{n:Janelle Whitcombe}", "Registered Nurse", "", "Contact\tExperience",
        "{p:503.555.0177}\tCharge Nurse, Cascade Ridge Hospital, 2019 to today",
        "{e:janelle.w@example.com}\tLeads a team of 14 on a surgical ward.",
        "{?:Portland, OR}\tStaff Nurse, Meadow Clinic, 2014 to 2019", "", "Skills\tEducation",
        "IV therapy, triage\tBSN, Oregon State, 2014", "Spanish (fluent)\tACLS and BLS certified", "", "References",
        "{n:Dr. Alan Petrakis}, Medical Director, {p:503.555.0120}", "{n:Rosa Quiñones}, RN, {p:971.555.0133}",
      ]
    ),
    (
      "Delivery note",
      [
        "DELIVERY NOTE\t\tNo. 55210", "", "Deliver to:\tInvoice to:", "{n:Mr K. Osei}\t{n:Mrs Lydia Marchetti}",
        "{a:Unit 4, Canal Works}\t{a:19 Beaumont Terrace}", "{a:Wharf Lane}\t{a:Stockport SK4 9ZZ}",
        "{a:Stockport SK1 9YZ}\t", "Tel. {p:0161 496 0417}\tTel. {p:07700 900 812}", "",
        "Qty\tDescription\tWeight", "2\tOak shelf, 90 cm, natural\t11.0 kg", "1\tBox of brackets, black\t1.2 kg", "",
        "Driver: {n:Tony B.}\tVan 7", "Received in good condition: {n:K. Osei}",
        "Please report damage within 48 hours on 0161 496 0100.",
      ]
    ),
    (
      "School trip",
      [
        "Year 5 trip to the Science Museum, 14 May", "", "Child\tEmergency contact\tPhone\tMedical",
        "{n:Abigail Turnbull}\t{n:Sue Turnbull} (gran)\t{p:01632 960 471}\tnone",
        "{n:Dev Chaudhry}\t{n:Anil Chaudhry}\t{p:07700 900 144}\tnut allergy, EpiPen",
        "{n:Ruby-Mae Stokes}\t{n:Kelly Stokes}\t{p:07700900381}\tasthma",
        "{n:Oskar Nilsen}\t{n:Marit Nilsen}\t{p:+47 019 04 417}\tnone",
        "{n:Zac Pemberton}\tDad, {n:Rob}\t{p:07700 900 902}\ttravel sick", "",
        "Leaders: {n:Miss Hartnoll}, {n:Mr Iqbal}, {n:Mrs O'Dowd}",
        "Back at school by 4.15 pm. Packed lunch, no fizzy drinks.",
      ]
    ),
    (
      "Loan statement",
      [
        "First Prairie Credit Union", "Loan Statement", "", "{n:Curtis J. Langford}\tStatement date: 10/31/2026",
        "{n:Dawn M. Langford}\tLoan number: {k:7004-41773-02}", "{a:PO Box 417}\tMember no. {k:220418}",
        "{a:Dodge City KS 67899}\t", "",
        "Previous balance\t$14,820.11", "Payment received 10/03 - thank you\t-$412.00", "Interest\t$61.75",
        "Late fee\t$0.00", "New balance\t$14,469.86", "", "Collateral: 2021 Ford F-150, VIN {?:1FTFW1E50MFA99999}",
        "Questions? Call us at 1-800-155-0144 or visit your local branch.",
      ]
    ),
    (
      "Email thread about a repair",
      [
        "From: Property Desk <{?:desk@example.org}>", "Sent: 03 March 2026 09:12",
        "To: {n:Hollis, Jamie} <{e:j.hollis@example.com}>", "Cc: {n:Sandra Mbatha}",
        "Subject: RE: Boiler at {a:Flat 2, 77 Tollgate Road}", "",
        "Hi {n:Jamie},", "",
        "{n:Dave} can come on Thursday between 8 and 12. His mobile is {p:07700 900 655}. If nobody is in, leave the key with {n:Mrs Papadakis} at no. 4.",
        "", "Kind regards", "{n:Sandra}", "",
        "On 2 March {n:Jamie Hollis} wrote:",
        "> No hot water since Sunday. Can you call my partner {n:Lexi} on {p:07700 900 656}?",
      ]
    ),
    (
      "Insurance card",
      [
        "NORTHSTAR HEALTH PLANS", "", "Member Name\tMember ID", "{n:DESTINY A HOLLOWAY}\t{k:NHP 4417 7332 01}",
        "Dependents\tGroup Number", "{n:MARCUS HOLLOWAY}\t{k:88-20417}", "{n:JADA HOLLOWAY}\tRxBIN 999417", "",
        "PCP: {n:SINGH, RAJ MD}\tPCP Phone: {?:(612) 555-0119}", "Copay: Office $25 Specialist $50 ER $250",
        "Effective 01/01/2026",
        "For claims write to {?:PO Box 9417, Minneapolis, MN 55499}",
      ]
    ),
    (
      "Minutes of a parents' council",
      [
        "Present: {n:Angela Fairweather} (Chair), {n:Bobby Nakamura}, {n:Cate O'Brien}, {n:Desmond Achebe}, {n:Efua Mensah}",
        "Apologies: {n:Frank Delacroix}", "", "1. Minutes of the last meeting were agreed.",
        "2. Playground. {n:Bobby} has three quotes. The cheapest is £4,250 from Playright Ltd.",
        "3. Summer Fair. {n:Efua} will book the bouncy castle. {n:Cate} asked for more helpers.",
        "4. AOB. {n:Mr Achebe} thanked the caretaker, {n:Len}, for clearing the snow.", "",
        "Next meeting: Tuesday 10 March, 7 pm, School Library", "{?:AF}, 12 February 2026",
      ]
    ),
    (
      "Tenancy inspection",
      [
        "Property: {a:Flat 9, Mariner's Court, 210 Harbour Road, Porlinch BS20 9ZZ}",
        "Tenant(s): {n:Chloe Bannister} & {n:Reece Whitlam}", "Inspected by: {n:P. Garrity}", "Date: 17/06/2026", "",
        "Room\tCondition\tComment", "Kitchen\tGood\tExtractor fan noisy", "Bathroom\tFair\tMould around the window",
        "Bedroom 1\tGood\tMark on carpet, see photo 3", "Lounge\tGood\t", "",
        "Smoke alarm tested: Yes. Gas meter: 04417. Keys held: 2 Yale, 1 Chubb.",
        "Tenant's comments: {n:Reece} says the heating cuts out at night.", "Signed: {n:C. Bannister}",
      ]
    ),
    (
      "Payroll register",
      [
        "PAYROLL REGISTER\tWEEK ENDING 06/12/26", "", "EMP#\tNAME\tDEPT\tHRS\tGROSS\tNET",
        "{k:1041}\t{n:ALVAREZ, HECTOR}\t200\t40.0\t880.00\t702.14",
        "{k:1043}\t{n:BOONE, TAMMY L}\t200\t38.5\t731.50\t598.80",
        "{k:1047}\t{n:DUBOIS, ANDRE}\t310\t40.0\t960.00\t751.33",
        "{k:1052}\t{n:KOWALCZYK, IRENA}\t310\t44.0\t1,058.00\t811.90",
        "{k:1060}\t{n:WASHINGTON, TERRELL JR}\t420\t40.0\t1,120.00\t866.02", "",
        "TOTAL\t\t\t202.5\t4,749.50\t3,730.19", "PREPARED BY {n:G. STEIN}",
      ]
    ),
    (
      "Family tree",
      [
        "The Family of {n:August and Wilhelmina Dreher}", "", "{n:August Dreher}, b. {b:4 Feb 1871} in Speyer, d. 1940",
        "m. 1896 {n:Wilhelmina Kohl}, b. {b:1874}, d. 1951", "  1. {n:Otto}, b. {b:1897}, killed 1917",
        "  2. {n:Frieda}, b. {b:12 Aug 1900}, m. {n:Carl Lindqvist}",
        "  3. {n:Hermann}, b. {b:1904}, emigrated to Ohio", "",
        "Photo: {n:Frieda} with the twins, about 1932.",
      ]
    ),
    (
      "Letter from a town in Austria",
      [
        "Stadtgemeinde Quellgries", "Bürgerservice, {?:Bahnhofstraße 15, 6999 Quellgries}", "", "{?:Frau}",
        "{n:Mag. Theresia Unterberger}", "{a:Innsbrucker Straße 88/2/14}", "{a:6999 Quellgries}", "",
        "Quellgries, am 14. Jänner 2026", "Sachbearbeiter: {n:Hr. Pichler}, DW 214", "GZ: {?:131-9/2026}", "",
        "Sehr geehrte {n:Frau Magistra Unterberger}!", "",
        "Ihr Ansuchen um einen Bewohnerparkplatz ist eingelangt. Bitte legen Sie den Zulassungsschein des",
        "Fahrzeugs {?:QU 417 BX} und die Meldebestätigung Ihres Sohnes {n:Valentin} (geb. {b:03.11.2004}) vor.",
        "SV-Nummer: {t:1237 010180}", "", "Mit freundlichen Grüßen", "{n:Pichler}",
      ]
    ),
    (
      "Customer list",
      [
        "Customers in arrears, June 2026", "", "No.\tCustomer\tContact\tTown\tPhone\tOwed",
        "{k:K-1003}\tHalcyon Dental Ltd\t{n:Moira Penhaligon}\t{?:Trewarth}\t{p:01632 960 041}\t£312.50",
        "{k:K-1017}\tBean & Leaf\t{n:Stuart Ng}\t{?:Bodwarren}\t{p:01632 960 077}\t£88.00",
        "{k:K-1022}\t{n:Mr T. Rosewarne}\tsame\t{?:Redmarsh}\t{p:01632 960 013}\t£1,204.10",
        "{k:K-1031}\tPenquarrow Boats\t{n:Jenna}\t{?:Pell}\t{p:01632 960 009}\t£45.99", "",
        "Reminder sent to all on 4 June. {n:Moira} promised payment by Friday.",
      ]
    ),
  ]
}
