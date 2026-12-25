/// What lies on a desk on an ordinary day: a prescription, an order, a statement for the police, the front of a card.
extension OtherPapers {
  static let desk: [(name: String, lines: [String])] = [
    (
      "Prescription label",
      [
        "GREENLEAF PHARMACY #0417", "{?:2210 W Dovecote St}  Tel (312) 555-0190", "",
        "Rx {k:7733204}   {n:Dr. H. LINDQUIST}", "{n:WESTBROOK, ELAINE}   DOB {b:07/19/51}",
        "{a:418 N PALOMA ST APT 2}", "AMLODIPINE 5 MG TABLET", "TAKE 1 TABLET BY MOUTH DAILY",
        "QTY 30   REFILLS 2 BEFORE 03/01/27", "Discard after 12/24/27",
      ]
    ),
    (
      "Witness statement",
      [
        "WITNESS STATEMENT", "(CJ Act 1967, s.9; MC Act 1980, ss.5A(3)(a) and 5B)", "",
        "Statement of: {n:Marlon Whitcroft}", "Age if under 18: Over 18\tOccupation: Bus driver", "",
        "On Tuesday 3 February 2026 at about 7.40 am I was driving the number 14 towards Eastgate. I saw a man I now know",
        "as {n:Terence Blakey} step out in front of a blue Corsa, registration {?:KX19 QZZ}. The driver, a woman in her thirties, stopped at once.",
        "My conductor, {n:Shanice}, rang for an ambulance. I gave my details to {n:PC Oduya}.", "",
        "Signature: {n:M. Whitcroft}\tSignature witnessed by: {n:PC 4417 Oduya}",
        "Home address: {a:12a Tannery Lane, Eastgate, Postcode EG4 9ZZ}",
        "Home telephone: {p:01632 960 852}\tMobile: {p:07700 900 852}",
      ]
    ),
    (
      "Online order",
      [
        "Order confirmed", "Hi {n:Bettina},",
        "thanks for shopping with Lampenhain Outlet. We'll let you know when your parcel is on its way.", "",
        "Order #{?:304-4417733-9900417}", "Placed on 12 December 2026", "",
        "Shipping address\tPayment", "{n:Bettina Krautwurst}\tMastercard ending in {?:0417}",
        "{a:Holunderquellweg 5b}\tTotal: €64.90", "{a:21999 Hamburg}", "{?:Germany}", "",
        "1 x Desk lamp Arc, brass, €59.95",
        "Delivery €4.95", "", "Need help? Visit our Help Centre or write to {?:help@example.com}.",
      ]
    ),
    (
      "Front of an identity card",
      [
        "BUNDESREPUBLIK DEUTSCHLAND", "PERSONALAUSWEIS / IDENTITY CARD", "", "{t:L01X00T47}", "Name / Surname / Nom",
        "{n:MUSTERFELD}", "[a] Geburtsname / Name at birth", "{n:GABLER}", "Vornamen / Given names / Prénoms",
        "{n:ERIKA LUISE}",
        "Geburtstag / Date of birth", "{b:12.08.1983}\tDEUTSCH", "Geburtsort / Place of birth", "BERLIN",
        "Gültig bis / Date of expiry", "01.08.2031",
      ]
    ),
    (
      "Lawyer's letter",
      [
        "HOLLOWAY PRICE & ASSOCIATES, P.C.", "Attorneys at Law", "", "March 4, 2026", "", "VIA CERTIFIED MAIL", "",
        "{n:Mr. Ricardo Villanueva}", "{a:3310 Agave Circle}", "{a:Las Cruces, New Mexico 88099}", "",
        "Re: Estate of {n:Consuelo Villanueva}, Case No. {k:PB-2026-00417}", "", "Dear {n:Mr. Villanueva}:", "",
        "This firm represents your sister, {n:Graciela Montoya}, as personal representative of your late mother's estate. Under",
        "the will dated June 2, 2019, you and your brother {n:Hector} each receive one third of the residue.",
        "Please call my assistant, {n:Peggy}, at 575-555-0140 to arrange a time.", "", "Very truly yours,", "",
        "{n:Douglas T. Holloway}", "cc: {n:G. Montoya}", "DTH/pk",
      ]
    ),
    (
      "Room to let",
      [
        "ROOM AVAILABLE from 1 March", "£620 pcm incl. bills, deposit £600", "",
        "Sunny double in friendly house share near the station. You'd live with {n:Imogen} (nurse), {n:Tariq} (PhD, never home)",
        "and a cat called Biscuit. No smokers, sorry!", "",
        "Text {n:Imogen} on {p:07700 900 271} or email {e:imogen.r@example.net}",
        "House: {a:41 Priory Road}, 5 min walk from Tesco",
      ]
    ),
    (
      "Donation receipt",
      [
        "Friends of Harlow Woods", "Registered Charity No. 0000417", "", "Receipt no. 2026-118",
        "Received with thanks from {n:Mr & Mrs Aldous Finch}", "the sum of one hundred and fifty pounds (£150.00)",
        "Gift Aid: Yes. Donor reference {k:FHW/20417}", "", "{n:Beryl Oakes}, Treasurer", "14 November 2026",
      ]
    ),
    (
      "Car rental agreement",
      [
        "RENTAL AGREEMENT {k:RA 4417733}", "", "Renter\tVehicle", "{n:Kofi Annor-Baidoo}\tToyota Yaris, white",
        "Licence no. {t:ANNOR 813190 K99ZZ}\tReg. {?:LB70 QZZ}", "Expires 14/09/2031\tMileage out 20,417",
        "{a:Flat 12, 9 Cordwainer Street}\tFuel 8/8", "{a:Preston PR1 9ZZ}", "",
        "Additional driver: {n:Esi Annor-Baidoo}, licence {t:ANNOR 963144 E99ZZ}",
        "Out: 06 AUG 2026 09:15   In: 13 AUG 2026 09:15",
        "Excess £1,000. Collision damage waiver declined. Initials: {?:KAB}",
      ]
    ),
    (
      "Club membership form in Spanish",
      [
        "CLUB NÁUTICO LA MARINA", "Solicitud de socio", "", "Nombre y apellidos\t{n:Iñaki Etxeberria Solano}",
        "Fecha de nacimiento\t{b:23/04/1979}", "DNI\t{t:00000000T}", "Domicilio\t{a:C/ Marineros, 8, 2.º izq.}",
        "Población\t{a:Laredo (Cantabria)}\tC.P.\t{a:39999}", "Teléfono\t{p:999 000 418}",
        "Correo\t{e:inaki@example.org}", "",
        "Presentado por los socios {n:Marcos Quijano} y {n:Lola Herrero}",
        "Cuota anual: 240 €. Domiciliación: {k:ES91 2100 0418 4502 0005 1332}",
      ]
    ),
    (
      "Shift plan",
      [
        "Week 24\tMon\tTue\tWed\tThu\tFri", "{n:Annika}\tE\tE\tL\t-\tL", "{n:Bogdan}\tL\tL\tE\tE\t-",
        "{n:Ceyda}\tN\tN\t-\t-\tN", "{n:Dieter W.}\t-\tE\tE\tL\tE", "{n:Dieter K.}\tsick\tsick\tL\tL\tL", "",
        "Swap requests to {n:Annika} by Friday. Holiday: {n:Fatma}, until 21 June.",
      ]
    ),
    (
      "Letter to a newspaper",
      [
        "Sir,",
        "Your leader of 9 May blames cyclists for the state of Bridge Street. As one who has walked it daily since 1961,",
        "I should like to say that the potholes came with the buses. {n:Councillor Ivor Pugh} promised us resurfacing",
        "in 2019. We are still waiting.", "", "{n:(Mrs) Winifred Satterthwaite}", "{a:Cobbler's Cottage, Lower Wick}",
      ]
    ),
    (
      "Lab order in a table",
      [
        "ORDER\tPATIENT\tDOB\tSEX\tTEST\tSTAT", "{?:A220417}\t{n:Nguyen, Thuy T}\t{b:02/11/1990}\tF\tCBC w/ diff\tN",
        "{?:A220418}\t{n:Baptiste, Jean-Luc}\t{b:12/30/1948}\tM\tPT/INR\tY",
        "{?:A220419}\t{n:Kowalski, Dana}\t{b:06/06/1975}\tF\tTSH, Free T4\tN",
        "{?:A220420}\t{n:O'Hara, Finnegan}\t{b:09/17/2011}\tM\tStrep A, rapid\tY", "",
        "Collected by {n:R. Mwangi} 08:15. Courier 10:30.",
      ]
    ),
  ]
}
