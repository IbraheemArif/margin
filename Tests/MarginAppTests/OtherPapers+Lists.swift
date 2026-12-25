/// Ten more, as different from the others as they could be: lists, papers that are written in capitals altogether, and papers
/// full of codes, currencies and abbreviations. Written before the finder had seen them, too.
extension OtherPapers {
  static let lists: [(name: String, lines: [String])] = [
    (
      "Flight ticket",
      [
        "ELECTRONIC TICKET RECEIPT", "", "PASSENGER NAME\tBOOKING REF\tISSUED",
        "{n:RAO/ANANYA MRS}\t{k:QX7T4M}\t02AUG26",
        "{n:RAO/VIKRAM MR}\t{k:QX7T4M}\t02AUG26", "", "TICKET NUMBER {k:000 2400417733}", "",
        "FLIGHT\tFROM\tTO\tDEP", "AI 131\tBOM MUMBAI\tLHR LONDON\t14AUG 0715",
        "AI 130\tLHR LONDON\tBOM MUMBAI\t29AUG 2110", "",
        "CLASS Y  BAG 23K  SEAT 34A  STATUS OK  NVB 14AUG  NVA 14AUG", "",
        "FARE INR 1,84,500.00  TAX YQ 12,300  TOTAL INR 1,96,800.00", "FORM OF PAYMENT CC VI {?:XXXXXXXXXXXX1111}", "",
        "CHECK-IN CLOSES 60 MIN BEFORE DEPARTURE. PHOTO ID REQUIRED.", "CONTACT {p:+91 08200 00417}",
      ]
    ),
    (
      "Class list with parents",
      [
        "Birchwood Elementary, Room 12", "Class list 2026/27, {n:Ms. Delgado}", "",
        "No.\tStudent\tParent\tPhone", "1\t{n:Aiden Brooks}\t{n:Laura Brooks}\t{p:555-0142}",
        "2\t{n:Chloe Nakagawa}\t{n:Ren Nakagawa}\t{p:555-0171}",
        "3\t{n:Mateo Fuentes}\t{n:Elena Fuentes}\t{p:555-0166}",
        "4\t{n:Priya Venkat}\t{n:Arun Venkat}\t{p:555-0103}", "5\t{n:Zoe Lark}\t{n:Hannah Lark}\t{p:555-0119}",
        "6\t{n:Omid Tehrani}\t{n:Shirin Tehrani}\t{p:555-0150}", "",
        "Trip to the Science Museum on May 14: bring lunch, a raincoat and $6.", "Nurse's office: 555-0100, ext. 12",
        "PTA meets the first Tuesday of the month in the gym.",
      ]
    ),
    (
      "Discharge summary",
      [
        "ST. ANSELM MEDICAL CENTER", "DISCHARGE SUMMARY", "",
        "Name: {n:Gutierrez, Rosalva}\tMRN: {k:00931847}", "DOB: {b:07/30/1954}\tSex: F",
        "Admitted: 03/02/2026\tDischarged: 03/06/2026", "Attending: {n:Oyelowo, T., MD}\tPCP: {n:Dr. Marchetti}", "",
        "DIAGNOSES: CHF exacerbation, HTN, T2DM, CKD stage 3", "ALLERGIES: NKDA", "",
        "HOSPITAL COURSE",
        "71 yo F with SOB for three days. BP 162/94, HR 88, RR 20, SpO2 91% on RA. BNP 1,240. ECG: AFib.",
        "IV Lasix 40 mg BID, then PO. Echo: EF 35%. Seen by Cardiology and PT. Weight down 4.2 kg.", "",
        "MEDICATIONS", "Lisinopril 10 mg PO daily", "Metformin 500 mg PO BID with meals", "Eliquis 5 mg PO BID",
        "Tylenol 650 mg PO q6h PRN pain", "",
        "FOLLOW-UP: Cardiology in 7 days, 555-0190. Daughter {n:Marisol} will drive her.", "",
        "Dictated by {n:T. Oyelowo, MD}. D: 03/06/2026 T: 03/07/2026 JOB: 4471",
      ]
    ),
    (
      "Indian payslip",
      [
        "KAVELI TEXTILES PVT LTD", "SALARY SLIP FOR THE MONTH OF JULY 2026", "",
        "EMP NAME\t{n:SURESH BABU K}\tEMP CODE\t{k:KT-20417}", "DESIGNATION\tSR SUPERVISOR\tDEPT\tWEAVING",
        "PAN\t{t:ABCXK1234F}\tUAN\t{k:999900417338}", "BANK A/C\t{k:90417004173382}\tIFSC\tZZZZ0000417",
        "DAYS PAID\t31\tLOP\t0", "",
        "EARNINGS\tAMOUNT\tDEDUCTIONS\tAMOUNT", "BASIC\t42,500.00\tPF\t5,100.00", "HRA\t17,000.00\tESI\t0.00",
        "DA\t6,250.00\tTDS\t3,400.00", "GROSS\t65,750.00\tTOTAL\t8,500.00", "",
        "NET PAY: RS. 57,250.00", "CTC PER ANNUM: RS. 9,48,000",
        "THIS IS A COMPUTER GENERATED SLIP. NO SIGNATURE REQUIRED.",
      ]
    ),
    (
      "Football team",
      [
        "Riverside Rovers U12, season 2026", "",
        "#\tPlayer\tPosition\tParent's mobile", "1\t{n:Ollie Hart}\tGK\t{p:07700 900 211}",
        "4\t{n:Kwame Asante}\tCB\t{p:07700 900 465}", "7\t{n:Finlay Moss}\tRW\t{p:07700 900 837}",
        "9\t{n:Jude Carney}\tST\t{p:07700 900 122}", "10\t{n:Theo Baptista}\tCM\t{p:07700 900 958}", "",
        "Coach: {n:Mick Farrell}, {p:07700 900 303}", "Training Tuesday and Thursday, 17:30, Moor Lane pitch 3",
        "Subs are £4 a week. Kit: red shirt, black shorts, red socks.",
        "FA Charter Standard Club. DBS checks are up to date.",
      ]
    ),
    (
      "Court summons",
      [
        "IN THE CIRCUIT COURT OF BEXLEY COUNTY", "CIVIL DIVISION", "",
        "{n:DOLORES M. WHITCOMB},", "     Plaintiff,", "v.\tCase No. {?:26-CV-004417}", "{n:RANDALL P. EASTON} and",
        "EASTON AUTO BODY, INC.,",
        "     Defendants.", "", "SUMMONS", "",
        "TO: {n:RANDALL P. EASTON}", "{a:1875 QUARRY ROAD}", "{a:BEXLEY, KY 40399}", "",
        "YOU ARE HEREBY SUMMONED to answer the complaint within 20 days after service. IF YOU FAIL TO DO SO, judgment by",
        "default may be entered against you. The hearing is on June 9, 2026 at 1:30 PM in Courtroom B.", "",
        "Attorney for Plaintiff: {n:Constance Reyes-Holt}, KBA No. {?:999417}",
        "WITNESS my hand and seal this 4th day of May, 2026.", "",
        "{n:Harold Nim}", "Clerk of the Court",
      ]
    ),
    (
      "Packing list",
      [
        "PACKING LIST / COMMERCIAL INVOICE", "", "SHIPPER\tCONSIGNEE",
        "Lin Feng Ceramics Co., Ltd.\tNordhaven Import ApS",
        "Foshan, Guangdong, CN\t{?:Havnegade 12, 9999 Kornby}, DK",
        "Attn: {n:Ms. Chen Yulan}\tAttn: {n:Mr. Mads Kjeldsen}",
        "{e:yulan@example.net}\t{e:mk@example.org}", "",
        "INV NO. LF-2026-0417  DATE 21-MAR-2026  TERMS FOB SHENZHEN  L/C 30 DAYS", "",
        "HS CODE\tGOODS\tQTY PCS\tUSD", "6911.10\tBOWL 15CM WHITE\t4,000 - 11,000\t1.84",
        "6911.10\tPLATE 27CM BLUE\t12,500\t2.35",
        "6912.00\tMUG 350ML\t8,640\t1.10", "", "TOTAL 1,040 CTNS  G.W. 14,250 KGS  CBM 62.4",
        "CONTAINER TGHU 417733 0  SEAL CN884120",
        "COUNTRY OF ORIGIN: CHINA. SAY US DOLLARS FIFTY-ONE THOUSAND ONLY.",
      ]
    ),
    (
      "Registration in Zurich",
      [
        "Stadt Seebach, Einwohnerdienste", "Anmeldung einer Person", "",
        "Name\t{n:Gerber-Rossi}", "Vorname\t{n:Letizia}", "Geburtsdatum\t{b:12. April 1991}",
        "AHV-Nr.\t{t:756.0000.0000.01}",
        "Neue Adresse\t{a:Seestrasse 140, 8999 Seebach}", "Bisherige Adresse\t{a:Via Nassiri 7, 6900 Lugano}",
        "Telefon\t{p:045 555 01 72}", "Arbeitgeber\tKantonsspital Seebach",
        "Ehepartner\t{n:Reto Gerber}, geb. {b:3. Mai 1988}", "",
        "Untermieter bei {n:Frau Heidi Zbinden}", "", "Bitte bringen Sie mit: Pass, Mietvertrag, Krankenkasse (KVG).",
        "Die Gebühr von CHF 20.00 zahlen Sie am Schalter.", "", "z. Hd. von {n:Herrn Caduff}, Schalter 3",
      ]
    ),
    (
      "Brazilian receipt",
      [
        "RECIBO DE ALUGUEL", "",
        "Recebi do {n:Sr. Joaquim Teixeira de Souza}, CPF {t:000.000.001-90}, RG {t:12.345.678-9},",
        "a quantia de R$ 1.850,00 referente ao aluguel de março de 2026 do imóvel da {a:Rua das Araucanas, 77, apto 302,}",
        "{a:Curitiba - PR, CEP 80999-000}.", "", "Pago por Pix, chave {e:joaquim.ts@example.com}.", "",
        "Curitiba, 5 de abril de 2026", "", "{n:Conceição Aparecida Lopes}", "Locadora, tel. {p:(39) 95555-0136}",
      ]
    ),
    (
      "Chat about a party",
      [
        "[12/03/26, 18:22] {n:Jonas}: who's bringing cake on saturday?",
        "[12/03/26, 18:24] {n:Freya Holm}: me! grandma wants chocolate",
        "[12/03/26, 18:25] {n:Jonas}: ok. it's at {n:Aunt Bev}'s, {a:9 Larch Close}, not at ours",
        "[12/03/26, 18:31] {p:+44 7700 900417}: hi it's {n:Priti}, new number",
        "[12/03/26, 18:32] {n:Freya Holm}: LOL finally. OMG so much to do",
        "[12/03/26, 18:40] {n:Jonas}: can someone pick up {n:Malik} from the station? train at 14:10",
        "[12/03/26, 18:41] {n:Priti}: I can. BTW parking is free on SAT",
        "[12/03/26, 18:45] {n:Freya Holm}: ask {n:Bev} first, 01632 960 555 is the pub",
      ]
    ),
  ]
}
