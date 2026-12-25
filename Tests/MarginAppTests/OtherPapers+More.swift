/// Twelve more, written after the finder had been repaired on the others, to see what it does with what it doesn't know.
extension OtherPapers {
  static let more: [(name: String, lines: [String])] = [
    (
      "German bank statement",
      [
        "Kontoauszug 8/2026\tBlatt 1 von 2", "Sparkasse Wendetal", "", "{?:HERRN}", "{n:JENS-UWE PETERMANN}",
        "{a:BIRKENWEG 17}", "{a:35999 WENDETAL}", "",
        "IBAN\t{k:DE89 3704 0044 0532 0130 00}", "Kontoinhaber\t{n:Jens-Uwe Petermann}", "",
        "Buchung\tVerwendungszweck\tBetrag EUR", "03.08.\tMIETE AUGUST {n:H. BRANDNER}\t-780,00",
        "05.08.\tEDEKA SAGT DANKE 4417\t-46,12",
        "07.08.\tGEHALT KLINKER GMBH\t2.914,33", "11.08.\t{n:SABINE PETERMANN} TASCHENGELD LEA\t-40,00",
        "14.08.\tSTADTWERKE ABSCHLAG 0826\t-112,00",
        "18.08.\tPAYPAL *STEAMGAMES\t-19,99", "", "Alter Saldo 1.204,18 H    Neuer Saldo 3.120,40 H",
      ]
    ),
    (
      "Birth certificate",
      [
        "CERTIFIED COPY OF AN ENTRY OF BIRTH", "Registration district Northerby\tSub-district Quayside", "",
        "1. Date and place of birth", "{b:Seventeenth March 1989}, Northerby General Hospital", "2. Name and surname",
        "{n:Eleanor Maud THISTLEWOOD}", "3. Sex", "Female",
        "4. Father's name and surname", "{n:Graham Peter THISTLEWOOD}", "5. Occupation", "Boat builder",
        "6. Mother's name and surname", "{n:Shirley Ann THISTLEWOOD}",
        "7. Maiden surname", "{n:GARSIDE}", "8. Usual address", "{a:3 Ropery Cottages, Northerby}", "9. Informant",
        "{n:G. P. Thistlewood}, father", "",
        "Registered 29 March 1989 by {n:J. Coulter}, Registrar",
        "CAUTION: THERE ARE OFFENCES RELATING TO FALSIFYING A CERTIFICATE.",
      ]
    ),
    (
      "Vet record",
      [
        "Paws & Claws Veterinary Clinic", "{?:88 Station Road, Millbrindle}\tTel: 01632 960 118", "",
        "Owner: {n:Mrs Denise Appleyard}\tPhone: {p:07700 900 526}", "Address: {a:Yew Tree House, Millbrindle MB2 9ZZ}",
        "Animal: Biscuit\tSpecies: Canine\tBreed: Beagle X", "Microchip: 999 112 004 417 733",
        "", "12/01/26  Vaccinated, DHPPi + L4. Wt 12.4 kg. HR 96. OK.",
        "03/02/26  Limping LH. RX: Metacam 0.1 mg/kg SID 5d. {n:Mrs A.} to ring on Friday.",
        "18/02/26  Better. Discussed diet with {n:Mr Appleyard}. Insured with FurPlan, policy {k:PP/8841170}.", "",
        "Vet: {n:Tomás Herrera MRCVS}",
      ]
    ),
    (
      "Hotel booking",
      [
        "Thank you, {n:Lindsey}! Your stay is confirmed.", "", "Hotel Mirasal ****",
        "Calle del Mar 4, 07999 Port Adrell, Mallorca", "+34 991 99 00 11", "",
        "Confirmation number: {k:3391.884.270}", "PIN code: 4417", "", "Guest name\t{n:Lindsey Okafor}",
        "Check-in\tFriday, 5 June 2026 (from 15:00)", "Check-out\tFriday, 12 June 2026 (until 11:00)",
        "Room\tDouble room with sea view", "Guests\t2 adults, 1 child (age 4)", "Price\t€ 1,148.00 incl. VAT",
        "Card\tVisa {?:4417}, exp. 09/28", "",
        "Special request: \"Late arrival, about 23:30. My husband {n:Chidi} is allergic to feathers.\"",
        "Free cancellation until 2 June 2026, 23:59 CEST.",
      ]
    ),
    (
      "Transcript of grades",
      [
        "UNIVERSITY OF WESTMARCH", "OFFICE OF THE REGISTRAR", "OFFICIAL TRANSCRIPT", "",
        "STUDENT: {n:NAKASHIMA, EMI R.}\tID: {k:900417733}", "BIRTHDATE: {b:22-FEB-2003}\tMAJOR: BIOL", "",
        "COURSE\tTITLE\tCR\tGR", "BIOL 101\tGENERAL BIOLOGY I\t4.0\tA-", "CHEM 111\tGENERAL CHEMISTRY\t4.0\tB+",
        "MATH 140\tCALCULUS I\t4.0\tA", "ENGL 102\tCOLLEGE WRITING\t3.0\tA",
        "HIST 210\tMODERN JAPAN\t3.0\tB", "", "TERM GPA 3.61  CUM GPA 3.61  CREDITS EARNED 18.0",
        "DEAN'S LIST SPRING 2024", "", "ISSUED TO: {n:EMI NAKASHIMA}", "{a:455 COLLEGE AVE APT 3C}",
        "{a:WESTMARCH, WA 98999}",
      ]
    ),
    (
      "French pay slip",
      [
        "BULLETIN DE PAIE", "Période du 01/10/2026 au 31/10/2026", "", "Employeur\tSalarié",
        "SARL MENUISERIE DUPRÉ\t{n:Mme KARIMA BENSAÏD}", "ZA des Fontaines\t{a:6 impasse du Lavoir}",
        "38999 VOIRON\t{a:38998 RIVES}", "",
        "N° de sécurité sociale\t{t:2 85 03 38 999 999 17}", "Matricule\t{k:00417}",
        "Emploi\tComptable, coefficient 225", "",
        "Rubrique\tBase\tTaux\tMontant", "Salaire de base\t151,67\t15,20\t2 305,38",
        "Heures sup. 25 %\t8,00\t19,00\t152,00", "CSG déductible\t2 414,50\t6,80 %\t164,19", "",
        "Net à payer\t1 912,44 €", "Virement le 31/10/2026, compte {k:FR76 3000 6000 0112 3456 7890 189}",
        "Congés payés : 12,5 jours", "Dans votre intérêt, conservez ce bulletin sans limitation de durée.",
      ]
    ),
    (
      "Parish newsletter",
      [
        "St Oswin's Parish News, Advent 2026", "",
        "We welcome {n:Father Dominic Achterberg}, who comes to us from Hull. {n:Father Dominic} plays the cello.",
        "Congratulations to {n:Nell and Arthur Pym}, who were married sixty years ago in this church.",
        "We remember {n:Joan Tullett}, who died on 3 November, and pray for {n:Bill} and the family.", "",
        "Rota for flowers", "6 December\t{n:Pat Hollis}", "13 December\t{n:Gwen Sayer}", "20 December\t{n:Mavis Tring}",
        "24 December\tall hands, please", "",
        "Coffee after Mass every Sunday. Mince pies welcome. The Christmas Fair raised £612.",
        "Parish office: 01632 960 004, Mon to Thu. Choir: ring {n:Hugh} on {p:01632 960 733}.",
      ]
    ),
    (
      "Turkish form",
      [
        "KİRA SÖZLEŞMESİ", "", "Kiraya veren\t{n:Ayşe Demirtaş}", "Kiracı\t{n:Mehmet Yıldırım}",
        "Kiracının T.C. kimlik no\t{t:90000000017}", "Telefon\t{p:0599 999 04 17}",
        "Adres\t{a:Gül Sokak No: 14 Daire 5, 34999 Kadıköy/İstanbul}", "Kira bedeli\t18.500 TL", "Depozito\t37.000 TL",
        "Başlangıç tarihi\t01.09.2026", "",
        "Kiraya veren\tKiracı", "{n:A. Demirtaş}\t{n:M. Yıldırım}",
      ]
    ),
    (
      "Sign-in sheet",
      [
        "VISITORS, PLEASE SIGN IN", "Date: Tues 9 June", "", "Name\tCompany\tTo see\tIn\tOut",
        "{n:J Okonedo}\tSwiftFix\t{n:Karen}\t9.05\t9.50", "{n:Bruno Castel}\tself\t{n:Mr Lau}\t9.40\t10.15",
        "{n:S. Whitty}\tNHS\t{n:Karen}\t10.00\t", "{n:Dee Dee Ramsay}\tDHL\tfront desk\t10.20\t10.22",
        "{n:Ali Raza}\tBT\tIT\t11.00\t12.30",
      ]
    ),
    (
      "Insurance letter in capitals",
      [
        "GREAT PLAINS MUTUAL LIFE", "NOTICE OF PREMIUM DUE", "", "{n:EDITH R VANDERHOOF}", "{a:1902 S 11TH ST}",
        "{a:LINDBROOK NE 68599}", "", "POLICY NUMBER\t{k:GL 4 417 733}", "INSURED\t{n:EDITH R VANDERHOOF}",
        "BENEFICIARY\t{n:WALTER VANDERHOOF}, SPOUSE",
        "PREMIUM DUE\t$84.17", "DUE DATE\tJANUARY 15 2027", "",
        "IF YOU HAVE PAID THIS PREMIUM PLEASE DISREGARD THIS NOTICE. TO CHANGE YOUR ADDRESS OR",
        "BENEFICIARY CALL YOUR AGENT {n:ROY DILLARD} AT {p:402-555-0116} OR WRITE TO US AT {?:PO BOX 81400}.",
        "MAKE CHECKS PAYABLE TO GREAT PLAINS MUTUAL LIFE. DO NOT SEND CASH.",
      ]
    ),
    (
      "Letter from a school in Ireland",
      [
        "Scoil Naomh Bríd", "Roll no. 99999X", "", "{n:Ms Aoibhinn Ní Mhurchú}", "{a:Teach na Mara}",
        "{a:Baile an Chrannaí}", "{a:Co. Kerry V99 X9X9}", "", "14 August 2026", "",
        "Dear {n:Aoibhinn},", "",
        "I am delighted that {n:Cillian} will join Junior Infants on 31 August. His teacher is {n:Múinteoir Sorcha}. His PPS number,",
        "{t:1234567TA}, is on our file and will only be used for the Department's records.",
        "The book rental is €45. {n:Mrs Hegarty} in the office will send you a link.", "", "Le gach dea-ghuí,",
        "{n:Pádraig Ó Sé}", "Principal",
      ]
    ),
    (
      "Repair order",
      [
        "KESTREL AUTO SERVICE", "WORK ORDER 88417", "", "CUSTOMER\tVEHICLE",
        "{n:Garrett Mbeki}\t2018 Subaru Outback 2.5i", "{p:(720) 555-0161}\tVIN {?:4S4BSANC5J3999999}",
        "{e:g.mbeki@example.net}\tPlate {?:CTY-04170}", "",
        "CONCERN: Customer states ABS light on, brakes squeal.",
        "CAUSE: LF wheel speed sensor open circuit. Pads at 2 mm.",
        "CORRECTION: Replaced sensor P/N 27540-FJ000. Replaced pads. Cleared DTC C0025.", "",
        "LABOR 2.4 HRS @ $145\t$348.00", "PARTS\t$211.37", "SHOP SUPPLIES\t$12.00", "TOTAL\t$571.37", "",
        "TECH: {n:Luis}  ADVISOR: {n:Shawna Pruitt}", "Customer called 4/17 @ 2:15, OK to proceed.",
      ]
    ),
  ]
}
