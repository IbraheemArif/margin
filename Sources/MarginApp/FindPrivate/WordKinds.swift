import Foundation

/// What the words around a name are, wherever they stand on papers. Each list goes by languages, so that a new one is a
/// line. All of them are in small letters and without accents, as `Token.small` is.
enum WordKinds {
  /// They stand before somebody and say that it is a person.
  static let titles = words(
    """
    d.ª d.a dª sr.ª sr.a dr.ª dr.a exma exmo ilma ilmo hrn
    mr mrs ms miss mx dr prof professor sir dame lord lady rev reverend fr sr sgt sergeant cpl capt captain lt lieutenant
    col colonel maj major gen officer detective judge justice hon messrs master
    fru frk
    herr herrn frau hr fr fraulein dipl-ing dipl.-ing dipl.-kfm dipl.-inf dipl
    dre docteur docteure professeur mag ddr mgr judr mudr bc doc
    m mme mlle mm mmes monsieur madame mademoiselle maitre me
    sr sra srta senor senora senorita don dona
    sig signor signora signorina dott dottssa ing avv
    dhr mevr mw heer mevrouw meneer mijnheer familie fam pan pani ir drs
    dna don dn lic arq rag geom dott.ssa sig.ra sig.na sig.re gent.mo gent.ma egr dra sra. srta. prof.ssa pr
    father sister brother mother aunt auntie uncle grandma grandpa granny coach deputy dep sheriff nurse rabbi imam cllr councillor pastor
    shri smt sri kumari bay bayan
    """)
  /// These are written small as well, right before a name: *mevrouw Van der Linden*.
  static let smallTitles = words(
    "sig sig.ra sig.na sig.ri dott dott.ssa avv geom rag ing sr sra srta hr fr prof dr mevrouw meneer mijnheer heer madame monsieur mademoiselle senor senora senhor senhora signor signora signorina don dona frau"
  )
  /// Between a title and a name: *Dr. med. dent. Renate Vollmer*.
  static let titleParts = words(
    "med dent rer nat phil jur ing habil h.c hc oec vet pol fh tu th eth univ mult ou et und and dr prof")
  /// Of those, the ones that are something else more often: *Major repairs*, *Officer*, *Judge*, *General*.
  static let weakTitles = words(
    "major gen officer judge justice master don fr sr hon me m mm pan pani bay ing sir lord lady detective ir dep nurse coach sheriff pastor fam pr lic sri mag doc bc mgr"
  )

  /// They follow a name and belong to it.
  static let suffixes = words(
    "jr sr ii iii iv md phd esq dds dvm rn mba cpa jd msc bsc beng meng llb llm pgce ma ba obe mbe cbe qc kc dipl")

  /// They stand between the parts of a name, small, or in capitals like the rest.
  static let particles = words(
    "al ap bin bint da dal das de degli dei del della den der des di do dos du e el ibn la las le lo los ten ter van vande"
      + " vander vom von y zu zum zur af av")

  /// Whoever is one of these to somebody is named right after it, or right before it.
  static let kin = words(
    """
    wife husband spouse partner son sons daughter daughters child children mother father parents brother brothers sister
    sisters niece nephew cousin aunt uncle grandson granddaughter grandmother grandfather grandchild stepson
    stepdaughter fiance fiancee widow widower neighbour neighbor friend friends colleague
    sohnes vaters bruders tochtern sohn sohne tochter kind kinder mutter vater bruder schwester ehefrau ehemann gatte gattin nichte neffe enkel enkelin
    nachbar nachbarin freund freundin
    fils fille femme epouse epoux mari mere pere frere soeur enfant enfants niece neveu conjoint conjointe voisin voisine
    hijo hija hijos esposa esposo marido mujer madre padre hermano hermana sobrino sobrina nieto nieta
    figlio figlia moglie marito fratello sorella zoon dochter vrouw echtgenoot broer zus moeder vader filho filha
    """)

  /// Somebody's, before one of those: *my daughter*.
  static let owners = words(
    "my his her their our your the mein meine meiner meinem meinen meines sein seine seiner seinem seinen seines ihr ihre ihrer ihrem ihren ihres unser unsere unserer unserem unseren unseres mon ma mes son sa ses notre votre"
      + " mi mis su sus nuestro nuestra mio mia suo sua mijn zijn haar meu minha a")

  /// What somebody does, behind the name: *…, Director*, *(chair)*.
  static let roles = words(
    """
    director manager head chair chairman chairwoman chairperson treasurer secretary president founder owner officer agent
    attorney lawyer solicitor barrister notary witness tenant landlord landlady principal teacher headteacher nurse
    doctor physician surgeon engineer architect designer gardener assistant administrator coordinator supervisor
    inspector executor trustee trustees guardian guarantor accountant bookkeeper consultant adviser advisor partner
    brother sister mother father wife husband son daughter spouse carer np rn md
    geschaftsfuhrer geschaftsfuhrerin leiter leiterin vermieter vermieterin mieter mieterin zeuge zeugin sachbearbeiter
    sachbearbeiterin anwalt anwaltin
    directeur directrice gerant gerante responsable assistante assistant maire notaire temoin locataire proprietaire
    locador locadora inquilina arrendador arrendadora arrendatario proprietario proprietaria inquilino locatore conduttore verhuurder huurder
    directora gerente abogado abogada testigo inquilino propietario notario
    """)

  /// Whoever is spoken to without a name.
  static let addressed = words(
    """
    sir madam customer resident residents colleague colleagues neighbour neighbours neighbor neighbors friend friends client parent parents
    team all everyone chairman chair tenant homeowner member members applicant student students
    kollege kollegin kollegen kolleginnen damen herren nachbar nachbarn eltern kunde kunden direktor doktor
    client cliente clients collegue collegues monsieur madame parents senores colega colegas signori collega
    """)

  /// A letter begins with them, and somebody follows.
  static let greetings = words(
    """
    dear hi hello hey
    liebe lieber hallo geehrte geehrter geehrten werte werter
    cher chere chers cheres bonjour
    estimado estimada querido querida hola gentile egregio caro cara geachte beste prezado prezada kaere kjaere basta szanowny szanowna drogi droga vazeny vazena sayin hyva
    """)

  /// It ends with them, and somebody signs. The first word is enough, since the line says nothing else.
  static let farewells = [
    "sincerely", "yours sincerely", "yours faithfully", "yours truly", "yours", "kind regards", "best regards",
    "warm regards", "regards", "best wishes", "respectfully", "with thanks", "many thanks", "love", "cordially",
    "mit freundlichen grussen", "freundliche grusse", "viele grusse", "beste grusse", "herzliche grusse",
    "hochachtungsvoll", "cordialement", "salutations distinguees", "bien a vous", "atentamente", "saludos", "un saludo",
    "cordiali saluti", "distinti saluti", "med venlig hilsen", "venlig hilsen", "med vennlig hilsen",
    "med vanliga halsningar", "vanliga halsningar", "ystavallisin terveisin", "z powazaniem", "s pozdravem",
    "saygilarimla", "met vriendelijke groet", "hoogachtend", "atenciosamente",
  ]

  /// Money or a call goes to somebody or comes from them, as on a statement: *TRANSFER TO …*, *signed by …*
  static let beforeTo = words(
    """
    transfer payment paid wire zelle venmo sent send received receipt deposit gift check cheque interac etransfer
    uberweisung zahlung virement versement paiement transferencia pago bonifico overboeking
    """)
  static let toOrFrom = words("to from an von a de para por da naar van")
  static let doneBy = words(
    """
    by signed witnessed prepared approved represented supervised taught driven written completed checked known called named
    appoint appoints appointed attn attention contact ask
    durch par por
    """)

  /// Whether a word is one of `companies`. *Sá* is a family in Portugal, and *SA* a company.
  static func isOfCompany(_ token: Token) -> Bool {
    companies.contains(token.small) && (token.small.count > 3 || token.plain.allSatisfy { $0.isASCII })
  }

  /// A run of capitals with one of these in it is a company, an office, a school or a shop, and nobody's name.
  static let companies = words(
    """
    lda ltda s.r.l s.p.a inc llc ltd limited corp corporation co plc llp lp pty company companies incorporated gmbh ag kg ohg ug ev e.v sarl sas
    sa eurl sci srl spa sl bv nv ab oy aps as pte
    bank banks bancorp savings credit mutual insurance assurance casualty financial finance capital holdings holding
    group partners partnership associates services service solutions systems software technologies technology
    consulting consultants logistics industries industrial manufacturing products enterprises ventures properties
    property realty lettings estates homes housing management development construction builders joinery cabinetry plumbing
    klinikum spital kantonsspital hopital ospedale ziekenhuis sjukhus
    electric electrical electronics energy power water gas oil depot utilities telecom communications wireless media press
    publishing studio studios design designs agency referencing foundation trust charity society association institute
    federation union council committee club league centre center clinic hospital hospice care surgery practice pharmacy dental
    medical medicine health healthcare laboratories laboratory labs lab university college academy school nursery
    kindergarten library museum gallery theatre theater church chapel cathedral parish mosque synagogue temple ministry
    department dept office authority agency bureau court police court registry embassy consulate
    solicitors attorneys lawyers accountants architects surveyors recruitment staffing travel airlines airways railway
    railways hotel hotels inn motel restaurant cafe coffee bakery diner grill pizza pizzeria bar pub brewery kitchen
    market markets supermarket store stores shop shops grocer grocers groceries foods food farm farms florist flowers
    books bookshop hardware furniture carpets fashion boutique jewellers jewelers salon barbers nails spa gym fitness
    cleaners cleaning laundry carwash garage motors auto autos tyres tires cycles fuel petrol parking taxi cabs
    storage removals movers roofing glazing windows landscaping landscapes nursery nurseries plants pet pets veterinary
    vet kennels toys sports music photography printing prints
    bank sparkasse volksbank versicherung versicherungen krankenkasse kasse stadtwerke werke amt verein stiftung praxis
    klinik krankenhaus apotheke schule gymnasium universitat hochschule verwaltung hausverwaltung gesellschaft
    genossenschaft backerei metzgerei buchhandlung autohaus
    banque caisse assurances mairie prefecture tribunal ecole lycee hopital clinique pharmacie boulangerie societe
    syndicat agence magasin
    gemeente afdeling stichting vereniging bedrijf condominio comune studio agenzia prefeitura cartorio
    banco seguros ayuntamiento colegio escuela hospital clinica farmacia panaderia tienda universidad empresa
    """)

  /// What the law calls a company. It stands behind its name, whatever that is made of.
  static let legalForms = words(
    "inc llc ltd limited corp corporation plc llp lp pty gmbh ag kg ohg ug sarl sas eurl sci srl spa sl bv nv ab oy aps lda ltda"
  )

  /// Behind an *&*: *Miller & Sons*.
  static let partners = words(
    "son sons daughter daughters co cie sohn sohne tochter fils figli hijos filhos zonen zn partner partners associates"
  )

  /// What stands before one of these is a role or a thing, and nobody's name: *the Tenants*, *los Vendedores*.
  static let articles: [WordSense.Language: Set<String>] = [
    .english: words("the"), .german: words("der die das den dem des ein eine einen einem einer"),
    .french: words("le la les l' du des au aux un une"), .spanish: words("el la los las al del un una"),
    .italian: words("il lo la i gli le l' del dello della dei degli delle al allo alla ai agli alle un una"),
    .dutch: words("de het een"), .portuguese: words("o a os as do da dos das ao aos um uma"),
    .other: words("the los las les os"),
  ]

  /// Families are called like these as well: *Ms Bell*, *Mr Church*. Somebody's title or first name can say more.
  static let eitherCompany = words(
    """
    banks farm farms chapel church court inn grocer market partners banks power waters gas oil depot barber
    diner nails books plants cycles windows homes temple trust union press parish storage taxi office
    """)

  /// Something is called by a name, and isn't that person: a street, a river, a prize, a law.
  static let places = words(
    """
    street st road rd lane ln avenue ave boulevard blvd drive crescent cres close terrace square sq highway hwy parkway
    pkwy row mews quay wharf gardens grove rise hill way walk place plaza court ct yard circle cir trail bridge gate
    park river lake creek falls bay beach island islands isle mount mountain mountains valley forest woods county city
    town township village port harbour harbor airport station entrance tower towers building house hall lodge manor cottage
    wing ward room suite floor
    prize award bursary scholarship medal cup trophy fellowship lecture day act law code syndrome disease test panel
    equation method plan fund bill period fixed saver tariff edition
    strasse str weg platz allee gasse ring damm ufer hof brucke berg tal
    rue place quai chemin allee impasse route pont
    calle avenida plaza paseo camino via viale piazza corso laan straat plein
    """)
  /// Families are called like these as well.
  static let eitherPlace = words(
    """
    lane hill park hall day wood woods lake gardens grove rivers bridge gate ward law close bay way walk mount
    place court ford fields field house bill banks berg hof brucke st row forest castle rise
    """)

  /// Saint, in front of a church, a school or a town.
  static let saints = words("st saint sankt san santa sainte ste sao")

  static let months = words(
    """
    january february march april may june july august september october november december
    jan feb mar apr jun jul aug sep sept oct nov dec
    januar februar marz mai juni juli oktober dezember
    janvier fevrier mars avril juin juillet aout septembre octobre novembre decembre
    enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre
    """)
  static let days = words(
    """
    monday tuesday wednesday thursday friday saturday sunday mon tue tues wed thu thur thurs fri sat sun
    montag dienstag mittwoch donnerstag freitag samstag sonntag lundi mardi mercredi jeudi vendredi samedi dimanche
    lunes martes miercoles jueves viernes sabado domingo
    """)

  /// Two letters that say in which state or province a town lies.
  static let states: Set<String> = Set(
    """
    AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC
    SD TN TX UT VT VA WA WV WI WY DC PR
    AB BC MB NB NL NS NT NU ON PE QC SK YT
    NSW VIC QLD ACT TAS
    """.split(whereSeparator: \.isWhitespace).map(String.init))

  static let and = words("and et und y e & og och en")

  static func words(_ list: String) -> Set<String> {
    Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
