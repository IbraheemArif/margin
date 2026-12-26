import CoreGraphics
import DeskKit
import MarginUI

/// One picture of the window at work, and what of it a phone shows.
struct SiteShot {
  typealias Work = @MainActor (SitePictures, Hand) throws -> Void

  /// What a phone shows. It is a quarter higher than wide, and chosen so that no word is cut at its edges.
  enum Phone {
    /// A part of the picture, in points of the window.
    case part(x: CGFloat, y: CGFloat, width: CGFloat)
    /// A part of a page that can be seen in the picture, in points of that page.
    case paper(page: Int, x: CGFloat, y: CGFloat, width: CGFloat)

    @MainActor
    func area(in hand: Hand) -> CGRect {
      let area: (corner: CGPoint, width: CGFloat)
      switch self {
      case .part(let x, let y, let width): area = (CGPoint(x: x, y: y), width)
      case .paper(let page, let x, let y, let width):
        let corner = hand.onPage(page, x, y)
        area = (corner, hand.onPage(page, x + width, y).x - corner.x)
      }
      return CGRect(origin: area.corner, size: CGSize(width: area.width, height: area.width * 1.25))
    }
  }

  /// The name of its files, and of the tool.
  let id: String
  let phone: Phone
  /// A window of its own for the phone, where the large one can't show what is meant for it, and what is done there.
  let own: (size: CGSize, work: Work)?
  let work: Work

  init(_ id: String, _ phone: Phone, own: (size: CGSize, work: Work)? = nil, _ work: @escaping Work) {
    (self.id, self.phone, self.own, self.work) = (id, phone, own, work)
  }

  /// The first page of the agreement. For a phone it is all that is printed on it, always at the same place.
  private static func front(_ id: String, _ work: @escaping Work) -> SiteShot {
    let window = CGSize(width: SitePictures.window.width, height: 1160)
    return SiteShot(id, .paper(page: 0, x: 40, y: 79, width: 532), own: (window, work), work)
  }
  /// The second one, where its two people sign.
  private static func back(_ id: String, _ work: @escaping Work) -> SiteShot {
    SiteShot(id, .paper(page: 1, x: 308, y: 448, width: 258), work)
  }

  static let highlight = front("highlight") { try $0.highlight($1) }
  /// For a phone the paper comes closer, so that the note beside it can be read.
  static let note = SiteShot(
    "note", .part(x: 132, y: 154, width: 935),
    own: (CGSize(width: 1148, height: 1500), { try $0.noteFromClose($1) })
  ) { try $0.note($1) }
  static let draw = front("draw") { try $0.drawArrow($1) }
  static let select = front("select") { try $0.pickRing($1) }
  static let text = front("text") { try $0.addText($1) }
  static let shapes = front("shapes") { try $0.box($1) }
  static let stamp = front("stamp") { try $0.stamp($1) }
  static let whiteOut = front("whiteout") { try $0.whiteOut($1) }
  static let edit = front("edit") { try $0.edit($1) }
  static let blackOut = front("blackout") { try $0.blackOut($1) }
  static let findPrivate = front("private") { try $0.findPrivate($1) }
  static let watermark = front("watermark") { try $0.watermark($1) }
  static let yours = front("yours") { try $0.yours($1) }

  /// The same twice, so that the website can write the name on the line.
  static let beforeSigning = back("sign-before") { try $0.getReadyToSign($1) }
  static let sign = back("sign") { try $0.sign($1) }
  static let date = back("date") { try $0.date($1) }

  static let fill = SiteShot(
    "fill", .paper(page: 0, x: 24, y: 22, width: 262), own: (SitePictures.window, { try $0.fillInFromClose($1) })
  ) { try $0.fillIn($1) }
  static let pick = SiteShot("pick", .part(x: 31, y: 155, width: 596)) { try $0.pick($1) }
  static let numbers = SiteShot(
    "numbers", .paper(page: 6, x: 28, y: 464, width: 330), own: (SitePictures.window, { try $0.numbersFromClose($1) })
  ) { try $0.numbers($1) }

  /// Each row is one sitting, and what comes later in it goes on from what was there.
  static let all = [
    [highlight], [note], [draw], [select], [text], [shapes], [stamp], [whiteOut], [edit], [blackOut], [findPrivate],
    [watermark], [yours], [beforeSigning, sign], [date], [fill], [pick], [numbers],
  ]
}

extension ToolbarPlace {
  /// What the website calls it.
  var siteName: String {
    switch self {
    case .tool(.editText): "edit"
    case .tool(.whiteOut): "whiteout"
    case .tool(.blackOut): "blackout"
    case .tool(.findPrivate): "private"
    case .tool(let tool): tool.rawValue
    case .yours: "yours"
    case .pickPages: "pick"
    case .numbers: "numbers"
    case .watermark: "watermark"
    case .further: "further"
    }
  }
}

/// `window.json`: where the buttons of the toolbar are in the pictures, in percent of them.
struct WindowPlaces: Codable {
  struct Place: Codable {
    var x, y, w, h: Double

    init(_ area: CGRect, in whole: CGRect = CGRect(origin: .zero, size: SitePictures.window)) {
      func share(_ part: CGFloat, of whole: CGFloat) -> Double { (part / whole * 10_000).rounded() / 100 }
      (x, w) = (share(area.minX - whole.minX, of: whole.width), share(area.width, of: whole.width))
      (y, h) = (share(area.minY - whole.minY, of: whole.height), share(area.height, of: whole.height))
    }
  }

  struct State: Codable {
    /// The button that is lit.
    var inHand: String
    /// What a phone shows of the picture. Nil if that is a window of its own.
    var phone: Place?
    var tools: [String: Place]
  }

  var width = Int(SitePictures.window.width)
  var height = Int(SitePictures.window.height)
  /// What is written on each button.
  var names: [String: String] = [:]
  /// They are in the same place whatever is in hand. This is where.
  var tools: [String: Place] = [:]
  var states: [String: State] = [:]
  /// The row of the toolbar and the row under it, as in *bar-sign*.
  var bar: Place?
  /// Around the name that was signed, in the picture *sign* and in the one for a phone.
  var signature: Place?
  var phoneSignature: Place?

  enum CodingKeys: String, CodingKey {
    case width, height, names, tools, states, bar, signature
    case phoneSignature = "signature-phone"
  }
}
