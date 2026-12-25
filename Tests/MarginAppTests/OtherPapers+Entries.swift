/// Lists whose entries are built alike, papers full of codes, names in the languages that write something before and behind
/// them, and the heads of letters with the phone of an office.
extension OtherPapers {
  static let entries: [(name: String, lines: [String])] = [
    (
      "Class directory in columns",
      [
        "Room 12 Family Directory", "Please do not share outside the class.", "",
        "{n:Vaszary, Orsolya}\t{n:Oyelaran, Folasade}\t{n:Tuivasa, Sione}",
        "{a:418 Larkspur Ct}\t{a:77 Old Mill Rd}\t{a:1290 Vesper Ave #6}", "{p:555-0143}\t{p:555-0186}\t{p:555-0121}",
        "{e:ovaszary@example.com}\t{e:fola@example.net}\t{e:sione.t@example.com}", "",
        "{n:Stone, Reed}\t{n:Ebbesen, Torkil}\t{n:Bell, Cherry}",
        "{a:9 Juniper Way}\t{a:3021 Hollow Oak Dr}\t{a:55 Quarry St}", "{p:555-0109}\t{p:555-0172}\t{p:555-0165}",
        "{e:stones@example.org}\t{e:tebbesen@example.com}\t{e:cherrybell@example.net}", "",
        "{n:Quispe, Yaneth}\t{n:Grzelak, Wit}\t{n:Mbeki-Lund, Pia}",
        "{a:640 Tamarack Ln}\t{a:18 Ferry Landing}\t{a:2207 Sable Creek Rd}",
        "{p:555-0134}\t{p:555-0158}\t{p:555-0117}",
        "{e:yquispe@example.com}\t{e:wit@example.org}\t{e:pia.ml@example.net}",
      ]
    ),
    (
      "Members of a choir",
      [
        "Cantores Minor, members and voices", "", "Soprano", "", "{n:Ottilie Farnborough}",
        "{a:Upper Lodge, Penquarrow}", "{p:01632 960 311}", "", "{n:Coral Banks}", "{a:7 Fisher Row, Penquarrow}",
        "{p:01632 960 318}", "", "{n:Ngozi Umeadi}", "{a:12 Station Cottages, St Orwen}", "{p:07700 900 418}", "",
        "Bass", "", "{n:Wendell Crouch}", "{a:31 Paradise Terrace, Penquarrow}", "{p:01632 960 340}", "",
        "{n:Miles Overy}", "{a:The Old Forge, Trewarth}", "{p:07700 900 466}",
      ]
    ),
    (
      "Open invoices",
      [
        "Offene Posten zum 30.06.2026", "", "Kunde\tRechnung\tFällig\tBetrag",
        "{n:Achterberg, Silke}\tRE-20417\t12.06.2026\t318,40", "{n:Bozkurt, Emre}\tRE-20422\t15.06.2026\t92,00",
        "{n:Dillschneider, Uwe}\tRE-20431\t19.06.2026\t1.204,75", "{n:Pfennig, Rosel}\tRE-20433\t19.06.2026\t64,10",
        "{n:Stark, Volker}\tRE-20440\t24.06.2026\t210,00", "{n:Winter, Hanne}\tRE-20441\t24.06.2026\t58,90", "",
        "Summe\t\t\t1.948,15", "Mahnung an {n:Frau Winter} ist raus. Skonto nur bei Zahlung binnen 10 Tagen.",
      ]
    ),
    (
      "Portuguese lease",
      [
        "CONTRATO DE ARRENDAMENTO URBANO", "",
        "Entre a Senhoria, {n:D.ª Leopoldina Marçal Fragoso}, viúva, contribuinte n.º {t:199999990}, residente na {a:Rua das Amoreirinhas, 31, 2.º Dto.,}",
        "{a:1299-999 Lisboa}, e os Inquilinos, {n:Sr. Dr. Aurélio Quintão Bastos} e {n:Benedita Sá Bastos}, é celebrado o presente contrato.",
        "",
        "1. A Senhoria dá de arrendamento aos Inquilinos a fração autónoma designada pela letra C.",
        "2. A renda mensal é de 780,00 €, a pagar até ao dia 8 por transferência para o IBAN {k:PT50 0002 0123 1234 5678 9015 4}.",
        "3. Os Inquilinos podem denunciar o Contrato com 120 dias de antecedência.", "",
        "Lisboa, 2 de março de 2026", "", "A Senhoria\tOs Inquilinos", "{n:Leopoldina Fragoso}\t{n:Aurélio Bastos}",
        "\t{n:Benedita Sá Bastos}",
      ]
    ),
    (
      "Spanish deed",
      [
        "ESCRITURA DE COMPRAVENTA", "",
        "En Zamora, a nueve de junio de dos mil veintiséis, ante mí, {n:Leandro Ibarreche Sanz}, Notario del Ilustre Colegio,",
        "", "COMPARECEN", "",
        "De una parte, como Vendedores, {n:D. Evaristo Peñalver Roldán} y su esposa, {n:D.ª Casilda Montejo Aguirre}, con DNI {t:00000000T} y",
        "{t:99999999R}, vecinos de Zamora, {a:calle Baldorrez, 17, 1.º A}.",
        "Y de otra, como Compradora, {n:D.ª Nieves Fuentes del Prado}, con NIE {t:X0000000T}.", "",
        "La Compradora entrega en este acto a los Vendedores la suma de 94.000 euros. Los Vendedores declaran que la finca está",
        "libre de cargas. El Registro de la Propiedad n.º 2 practicará la inscripción.", "",
        "Firman los Comparecientes, y yo, el Notario, DOY FE.", "",
        "{n:Evaristo Peñalver}\t{n:Casilda Montejo}\t{n:Nieves Fuentes}",
      ]
    ),
    (
      "French handover of a flat",
      [
        "ÉTAT DES LIEUX DE SORTIE", "",
        "Le Bailleur : {n:M. Jean-Loup VERGNAUD}, {a:4 bis, allée des Tilleuls, 69998 LYON}",
        "Les Locataires : {n:Mme Odile KERBRAT}, {n:M. Yannick LE GOFF}",
        "Pour l'Agence : {n:Sylvaine Pons}, gestionnaire", "",
        "PIÈCE\tSOLS\tMURS\tREMARQUES", "Entrée\tTBE\tBE\tRAS", "Séjour\tBE\tEU\ttrou au mur nord", "WC\tTBE\tTBE\tRAS",
        "SDB\tBE\tBE\tjoint à refaire", "", "Compteur EDF : HP 20417, HC 11830. Clés remises : 3. Badge : 1.",
        "Les Locataires laissent leur nouvelle adresse : {a:12 rue du Four, 29998 QUIMPER}. Le Bailleur restitue le dépôt sous un mois.",
        "", "Fait à Lyon le 30/06/2026 en deux exemplaires", "{n:J.-L. VERGNAUD}\t{n:O. KERBRAT}\t{n:Y. LE GOFF}",
      ]
    ),
    (
      "Italian minutes of owners",
      [
        "CONDOMINIO {?:VIA GARIBALDI 9}", "Verbale di Assemblea Ordinaria", "",
        "Presenti: {n:TRONCHETTI Luisa} (mill. 88,4), {n:DELL'ORTO Saverio} (mill. 102,1), {n:PACE Serena} (mill. 75,0), Eredi {n:Balsamo} (mill. 64,2)",
        "Presiede il {n:Geom. Silvano Raimondi}. Funge da Segretario la {n:Sig.ra Pace}.", "",
        "1. L'Amministratore espone il Consuntivo 2025. L'Assemblea approva.",
        "2. Il Conduttore dell'int. 6, {n:sig. Omar Haddadin}, chiede di installare un climatizzatore. I Condomini approvano.",
        "3. Varie. Il Portiere segnala una perdita in cantina. CIG e DURC del Fornitore sono agli atti.", "",
        "Il Presidente\tIl Segretario", "{n:S. Raimondi}\t{n:S. Pace}",
      ]
    ),
    (
      "Expert opinion with titles",
      [
        "Sachverständigenbüro Kranzbühler",
        "Tel. (0 61 56) 99 00-0, Fax -99, Durchwahl {n:Frau Zöller} {p:(0 61 56) 99 00-17}", "",
        "Gutachten Nr. 88/2026", "", "Auftraggeber: {n:Prof. Dr. Dr. h.c. Adalbert Nierhoff}",
        "Bearbeiter: {n:Dipl.-Ing. (FH) Swantje Kranzbühler}",
        "Ortstermin: 11.05.2026, anwesend der Eigentümer, die Mieterin {n:Gesine OELRICHS-VOSS}, der Hausverwalter", "",
        "Die Mieterin gibt an, dass der Schaden im Februar entstand. Der Eigentümer widerspricht. Gemessen wurden nach DIN 4108 im",
        "Bad 84 % rF, in der Küche 61 % rF. Der Hausverwalter hat am 02.03. eine Firma beauftragt.", "",
        "Der Unterzeichnende versichert, das Gutachten nach bestem Wissen erstellt zu haben.", "", "{n:Kranzbühler}",
        "Verteiler: {n:Nierhoff}, {n:Oelrichs-Voss}, HV, RA {n:Dr. Pelzing}",
      ]
    ),
    (
      "Ward round",
      [
        "WARD 6B HANDOVER 0730", "", "BED\tPATIENT\tDX\tPLAN",
        "1\t{n:ABARA, CHIKE}\tNSTEMI, LVEF 35%\tECHO, DAPT, CARDS R/V",
        "2\t{n:LOMAX, DORIS}\tCOPD EXAC\tNEBS, ABG 1000", "3\t{n:TREVANION, GUY}\tAKI ON CKD 3\tIVF, STOP ACEI",
        "4\tEMPTY\t\tCLEAN", "5\t{n:SOTO, INMACULADA}\tCVA, NBM\tSALT, CT HEAD",
        "6\t{n:BOOTH, FAY}\tUTI, NOF #\tNWB, OT/PT", "",
        "JOBS: TTO BED 2. TROP BED 1 AT 0900. MRSA SWAB BED 5. DNACPR FORM BED 3 WITH SHO. NOK OF BED 5 ({n:MR SOTO}) TO CALL BACK.",
        "BLEEP 4417 FOR REG. {n:DR OYINLOLA} ON CALL FROM 2000.",
      ]
    ),
    (
      "Letter with a full letterhead",
      [
        "TARRAGON & VEITCH LLP\t\tT: +44 (0)131 496 0200", "Chartered Surveyors\t\tF: +44 (0)131 496 0201",
        "{?:14 Atherly Crescent, Edinburgh EH3 9ZZ}\t\tDX ED 417 | VAT No. {?:GB 000 0000 00}", "",
        "Our ref: TV/HS/20417\tYour ref: {k:LUM/0091}", "", "{n:Ms Philomena Lumsden}", "{a:2F1, 88 Comfrey Bank}",
        "{a:Edinburgh EH4 9ZZ}", "", "8 April 2026", "",
        "Dear {n:Ms Lumsden}", "", "THE COMMON REPAIR AT {?:88 COMFREY BANK}", "",
        "We act for the Owners. The Contractor will start on Monday, and the Residents are asked to clear the stair. The Factor",
        "will hold keys. If you need the Contractor out of hours, ring {n:Calum} on {p:07700 900 733}.", "",
        "Yours sincerely", "", "{n:Hamish Struan BSc MRICS}", "for Tarragon & Veitch LLP",
      ]
    ),
  ]
}
