import Foundation

/// How addresses are written, country by country. A new one is a line.
enum AddressWords {
  /// After a number and a name: *14 Alder Lane*.
  static let streets = WordKinds.words(
    """
    street st str road rd lane ln avenue ave av boulevard blvd drive dr court ct crescent cres place pl way terrace ter square sq
    highway hwy row close gardens gdns quay circle cir trail trl parkway pkwy mews rise hill grove walk wharf yard steps mead end
    green park view heights hts alley loop pike plaza crossing path parade esplanade broadway gate bank vale croft drove cottages villas houses mansions flats almshouses
    """)
  static let directions = WordKinds.words(
    "n s e w ne nw se sw north south east west northeast northwest southeast southwest")

  /// Before the name, with a number before that or behind it: *4 bis, rue du Moulin*, *Calle Mayor 12*.
  static let latinStreets = WordKinds.words(
    """
    rue avenue av boulevard boul bd bld place pl allee allees chemin ch impasse imp quai route rte cours square sentier passage ruelle montee
    calle c carrer avenida avda paseo plaza camino carretera ronda travesia avinguda
    via viale piazza piazzale corso vicolo largo strada lungomare
    rua travessa largo praca estrada alameda
    ul ulica al aleja os ulice utca
    """)
  /// One word, and the number behind it: *Birkenallee 9*, *Keizersgracht 12*.
  static let joinedStreets = Finder(
    #"(?:strasse|str|weg|platz|allee|gasse|ring|damm|ufer|hof|markt|stieg|pfad|wall|graben|chaussee|promenade|steig|straat|laan|plein|gracht|kade|dijk|singel|gatan|vagen|vej|gade|veien|gata|katu|tie)$"#
  )
  /// The same as words of their own: *Lange Gasse 9*, *Hoge Kade 12*.
  static let partedStreets = WordKinds.words(
    "str strasse weg platz allee gasse ufer damm graben chaussee steig markt straat plein gracht kade laan gade gatan vagen"
  )
  /// *Am Neuen Tor 3*, *Unter den Linden 5*
  static let beforeStreets = WordKinds.words(
    "am an auf im in hinter hinterm unter unterm vor zum zur bei beim ober neben alte alter altes neue neuer grosse kleine lange kurze obere untere"
  )
  static let boxes = [
    "po box", "p.o box", "post office box", "postfach", "bp", "boite postale", "apartado", "casella postale", "postbus",
    "caixa postal",
  ]

  static let units = WordKinds.words(
    """
    flat apt apartment unit suite ste room rm floor fl level bldg building block lot penthouse studio
    wohnung whg stiege tur top haus app appt appartement batiment bat escalier esc porte piso puerta interno int scala etage
    andar apto bus boite
    """)
  /// *2. OG links*, *3e étage*, *1st floor*
  static let floors = WordKinds.words(
    "og ug eg dg stock obergeschoss etage floor piso piano andar verdieping tv th mf sal")
  static let sides = WordKinds.words(
    "links rechts mitte left right gauche droite front rear izq izda dcha dcho dto dta esq frente fte")

  /// Somebody's house has a name, which only says something beside a street or a town.
  static let houses = WordKinds.words(
    """
    house cottage cottages flat farm farmhouse hall lodge court barn villa villas mill forge loft manor residence building buildings tower
    towers mansions mansion grange rectory vicarage chalet flats apartments bungalow chantry priory abbey croft homestead ranch estate
    haus hof gut schloss maison domaine chateau mas ferme casa finca cascina quinta huis boerderij wharf works
    """)
  /// *Dodge City*, *Newton Centre*
  static let inTowns = WordKinds.words("city town village center centre junction")

  /// Of those, the ones where people live, which say it together with a town: *The Vicarage, Askrigg*.
  static let homes = WordKinds.words(
    "house cottage cottages farm farmhouse lodge barn villa mill manor grange rectory vicarage chalet bungalow croft homestead ranch forge"
  )
  static let houseArticles = WordKinds.words("the les le la el los las villa haus casa")

  static let countries = WordKinds.words(
    """
    uk usa england scotland wales ireland canada australia germany deutschland france austria osterreich switzerland schweiz suisse
    spain espana italy italia netherlands nederland belgium belgique belgie portugal poland polska denmark danmark sweden sverige
    norway norge finland luxembourg brasil brazil mexico india
    """)

  /// A code that is written on every envelope of a country.
  struct Code: Sendable {
    let country: String
    /// One pattern for each word that it is made of.
    let words: [Finder]
    /// The town stands behind it, and has to.
    let isBeforeTown: Bool
    /// The states of the country, of which one stands right before it. Nil if none does.
    let states: Set<String>?
    let weight: Reason.Weight

    init(
      _ country: String, _ words: [String], isBeforeTown: Bool = false, states: Set<String>? = nil,
      _ weight: Reason.Weight
    ) {
      self.country = country
      self.words = words.map { Finder("^(?:" + $0 + ")$") }
      (self.isBeforeTown, self.states, self.weight) = (isBeforeTown, states, weight)
    }
  }

  static let americanCode = Finder(#"^\d{5}(-\d{4})?$"#)
  /// Where they are written out before the code: *Las Cruces, New Mexico 88099*.
  static let stateNames: Set<String> = Set(
    """
    alabama;alaska;arizona;arkansas;california;colorado;connecticut;delaware;florida;georgia;hawaii;idaho;illinois;indiana
    iowa;kansas;kentucky;louisiana;maine;maryland;massachusetts;michigan;minnesota;mississippi;missouri;montana;nebraska
    nevada;new hampshire;new jersey;new mexico;new york;north carolina;north dakota;ohio;oklahoma;oregon;pennsylvania
    rhode island;south carolina;south dakota;tennessee;texas;utah;vermont;virginia;washington;west virginia;wisconsin;wyoming
    """.split(whereSeparator: { $0 == ";" || $0 == "\n" }).map(String.init))

  static let codes: [Code] = [
    Code("United States", [#"\d{5}(-\d{4})?"#], states: WordKinds.states, .strong),
    Code("Australia", [#"\d{4}"#], states: ["NSW", "VIC", "QLD", "SA", "WA", "TAS", "ACT", "NT"], .strong),
    Code("Canada", [#"[ABCEGHJ-NPRSTVXY]\d[A-Z]"#, #"\d[A-Z]\d"#], .strong),
    Code("Canada, as one", [#"[ABCEGHJ-NPRSTVXY]\d[A-Z]-?\d[A-Z]\d"#], .strong),
    Code("Britain", [#"[A-Z]{1,2}\d[A-Z\d]?"#, #"\d[ABD-HJLNP-UW-Z]{2}"#], .strong),
    Code("Britain, as one", [#"[A-Z]{1,2}\d[A-Z\d]?\d[ABD-HJLNP-UW-Z]{2}"#], .strong),
    Code("Ireland", [#"[AC-FHKNPRTV-Y]\d[\dW]"#, #"(?=.*[A-Z])(?=.*\d)[0-9AC-FHKNPRTV-Y]{4}"#], .strong),
    Code("The Netherlands", [#"[1-9]\d{3}"#, #"[A-Z]{2}"#], isBeforeTown: true, .strong),
    Code("Germany, France, Spain, Italy", [#"([DFEI]-)?\d{5}"#], isBeforeTown: true, .fair),
    Code("Poland", [#"\d{2}-\d{3}"#], isBeforeTown: true, .strong),
    Code("Portugal", [#"\d{4}-\d{3}"#], isBeforeTown: true, .strong),
    Code("Sweden", [#"\d{3}"#, #"\d{2}"#], isBeforeTown: true, .weak),
    Code(
      "Switzerland, Austria, Belgium, Denmark, Norway", [#"((A|CH|B|DK|N|L)-)?[1-9]\d{3}"#], isBeforeTown: true, .weak),
    Code("Brazil", [#"\d{5}-\d{3}"#], .strong),
  ]
}
