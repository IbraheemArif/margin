import CoreGraphics
import DeskKit
import MarginUI

/// One picture of the window at work, and what of it a phone shows.
struct SiteShot {
  typealias Work = @MainActor (SitePictures, Hand) throws -> Void

  /// The name of its files, and of the tool.
  let id: String
  /// The part for a phone, in points of the window. It is a quarter higher than wide, and chosen so that lines end in it
  /// where they can.
  let phone: CGRect
  /// A narrow window of its own for the phone, where what belongs together lies too far apart in the large one.
  let narrow: Work?
  let work: Work

  init(
    _ id: String, phone x: CGFloat, _ y: CGFloat, width: CGFloat, narrow: Work? = nil, _ work: @escaping Work
  ) {
    (self.id, self.narrow, self.work) = (id, narrow, work)
    phone = CGRect(x: x, y: y, width: width, height: width * 1.25)
  }

  static let highlight = lease("highlight", { try $0.markLease($1, zoom: 1.4) }, { try $0.markLease($1, zoom: 1.36) })
  /// The same page with another tool in hand.
  static let note = lease("note", { $1.model.pickUp(.note) }, { $1.model.pickUp(.note) })
  static let draw = lease("draw", { $1.model.pickUp(.draw) }, { $1.model.pickUp(.draw) })

  private static func lease(_ id: String, _ narrow: @escaping Work, _ work: @escaping Work) -> SiteShot {
    SiteShot(id, phone: 258, 112, width: 636, narrow: narrow, work)
  }

  /// The blank is at the left of the form, and what the margin says about it at the right.
  static let fill = SiteShot("fill", phone: 231, 112, width: 664, narrow: { try $0.fillInNarrow($1) }) {
    try $0.fillIn($1)
  }
  /// The same twice, so that the website can write the name on the line.
  static let beforeSigning = SiteShot("sign-before", phone: 200, 214, width: 548) { try $0.getReadyToSign($1) }
  static let sign = SiteShot("sign", phone: 200, 214, width: 548) { try $0.sign($1) }
  static let date = SiteShot("date", phone: 446, 114, width: 628) { try $0.date($1) }
  static let yours = SiteShot("yours", phone: 132, 158, width: 580) { try $0.yours($1) }
  static let edit = SiteShot("edit", phone: 323, 112, width: 630) { try $0.edit($1) }
  static let findPrivate = SiteShot("private", phone: 362, 200, width: 540) { try $0.findPrivate($1) }
  static let blackOut = SiteShot("blackout", phone: 194, 112, width: 696, narrow: { try $0.blackOut($1, zoom: 1.3) }) {
    try $0.blackOut($1, zoom: 1.5)
  }
  static let pick = SiteShot("pick", phone: 24, 155, width: 596) { try $0.pick($1) }
  static let numbers = SiteShot("numbers", phone: 250, 165, width: 578) { try $0.numbers($1) }
  static let watermark = SiteShot("watermark", phone: 357, 180, width: 548) { try $0.watermark($1) }

  /// Each row is one sitting, and what comes later in it goes on from what was there.
  static let all = [
    [highlight, note, draw], [fill], [beforeSigning, sign], [date], [yours], [edit], [findPrivate], [blackOut], [pick],
    [numbers], [watermark],
  ]

  /// Tools without a picture of their own. The website lays their toolbar over another picture.
  static let onlyBars: [ToolbarTool] = [.select, .text, .shapes, .stamp, .whiteOut]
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
