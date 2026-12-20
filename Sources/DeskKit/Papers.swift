import AppKit
import CoreText
import MarginUI

/// Made-up documents that look like everyday ones. Nobody in them exists.
public enum Papers {
  static let size = CGSize(width: 612, height: 792)

  /// A form for the first visit to an animal clinic, with one blank of every kind.
  public static func form() -> Data {
    pdf(1) { paper, _ in
      paper.write("New patient", .display(31), at: (40, 59))
      paper.write("Foundry Lane Animal Clinic", .plain(9.5, grey: 0.38), right: (572, 48))
      paper.write("Please fill in every line", .plain(9.5, grey: 0.38), right: (572, 61.5))
      func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ name: String) {
        paper.line(x, y, width)
        paper.write(name, .plain(9.5), at: (x, y + 12))
      }
      func squares(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ count: Int, _ name: String) {
        paper.box(CGRect(x: x, y: y, width: width, height: 20), columns: count)
        paper.write(name, .plain(9.5), at: (x, y + 32))
      }
      line(40, 126, 322, "Your name")
      line(392, 126, 180, "Phone")
      line(40, 172, 532, "Address")
      line(40, 218, 322, "City")
      squares(392, 199, 102.75, 6, "Postcode")
      line(40, 276, 212, "Your animal’s name")
      squares(292, 257, 136.75, 8, "Born (day, month, year)")
      for (x, name) in [(462.0, "Cat"), (512.0, "Dog")] {
        paper.box(CGRect(x: x, y: 261, width: 12, height: 12), columns: 1)
        paper.write(name, .plain(9.5), at: (x + 18, 270.5))
      }
      paper.line(40, 324, 532)
      line(40, 348, 532, "Anything we should know?")
    }
  }

  /// A rental agreement: two pages to send, and a page of private notes that got in with them.
  public static func agreement() -> Data {
    pdf(3) { paper, number in
      switch number {
      case 1: agreementFront(paper)
      case 2: agreementBack(paper)
      default: agreementNotes(paper)
      }
    }
  }

  /// A short agreement with a line to sign and a date for each of two people.
  public static func twoToSign() -> Data {
    pdf(1) { paper, _ in
      paper.write("Garden share", .display(31), at: (54, 80))
      paper.paragraph(
        "Nora Ellis and Olive Penn look after the garden behind 22 Quill Street together. Each of them waters it on "
          + "three days of the week, and both of them pick what grows there. They sign below to say so.",
        .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 90), leading: 18)
      for (y, name) in [(300.0, "Signature of Nora Ellis"), (400.0, "Signature of Olive Penn")] {
        paper.line(54, y, 260)
        paper.write(name, .plain(9.5), at: (54, y + 13))
        paper.line(370, y, 150)
        paper.write("Date", .plain(9.5), at: (370, y + 13))
      }
    }
  }

  /// An application to rent a flat, where many blanks ask for an address, a name or a phone number, and few of them are
  /// the applicant's own: a table of former addresses, the employer, somebody to call in an emergency, and a second
  /// applicant who signs as well.
  public static func traps() -> Data {
    pdf(2) { paper, number in
      func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ name: String) {
        paper.line(x, y, width)
        paper.write(name, .plain(9.5), at: (x, y + 12))
      }
      func person(at top: CGFloat, _ heading: String) {
        paper.write(heading, .bold(12), at: (54, top))
        line(54, top + 40, 300, "Name")
        line(380, top + 40, 180, "Phone")
        line(54, top + 86, 506, "Address")
      }
      guard number == 1 else {
        paper.write("Signatures", .display(26), at: (54, 70))
        for (top, heading) in [(120.0, "First applicant"), (260.0, "Second applicant")] {
          paper.write(heading, .bold(12), at: (54, top))
          line(54, top + 40, 300, "Name")
          line(54, top + 90, 300, "Signature")
          line(390, top + 90, 170, "Date")
        }
        return
      }
      paper.write("Tenancy application", .display(26), at: (54, 62))
      paper.write("About you", .bold(12), at: (54, 100))
      line(54, 136, 300, "Your name")
      line(380, 136, 180, "Phone")
      line(54, 178, 506, "Address")
      line(54, 220, 300, "City")
      line(380, 220, 180, "Postcode")
      paper.write("Former addresses in the last three years", .bold(12), at: (54, 266))
      for (x, name) in [(58.0, "Address"), (318.0, "City"), (448.0, "Postcode")] {
        paper.write(name, .plain(9.5), at: (x, 286))
      }
      for row in 0..<3 {
        let y = 292 + CGFloat(row) * 26
        for (x, width) in [(54.0, 260.0), (314.0, 130.0), (444.0, 116.0)] {
          paper.box(CGRect(x: x, y: y, width: width, height: 26), columns: 1)
        }
      }
      person(at: 400, "Your employer")
      person(at: 540, "Emergency contact")
    }
  }

  /// The names of the lines on each page of `longForm`, from the top.
  public static let longFormNames = [
    "Your name", "First name", "Last name", "Phone", "Email", "Address", "City", "Postcode", "City and postcode",
    "Date",
  ]

  /// Where a line of `longForm` is, measured down from the top of the page: the line itself is the foot of it.
  public static func longFormLine(_ row: Int) -> CGRect {
    CGRect(x: 72, y: 104 + CGFloat(row) * 62, width: 468, height: 22)
  }

  /// A long form that asks for the same ten things on each page, as forms of an office do for each person.
  public static func longForm(_ count: Int) -> Data {
    pdf(count) { paper, number in
      paper.write("Part \(number)", .display(26), at: (72, 70))
      for (row, name) in longFormNames.enumerated() {
        let area = longFormLine(row)
        paper.line(area.minX, area.maxY, area.width)
        paper.write(name, .plain(9.5), at: (area.minX, area.maxY + 12))
      }
    }
  }

  /// Like many forms of an office: the same words in two languages on each page, and a box to sign in.
  public static func office() -> Data {
    pdf(2) { paper, number in
      paper.write(number == 1 ? "Application" : "Second page", .display(26), at: (54, 80))
      for (index, name) in ["Address/Adresse", "City/Ville", "Name/Nom", "Nora Ellis, applicant"].enumerated() {
        let y = 130.0 + Double(index) * 50
        paper.write(name, .plain(11), at: (54, y))
        paper.line(54, y + 24, 300)
      }
      guard number == 1 else { return }
      paper.write("Sign within border", .plain(10), at: (230, 420))
      paper.box(CGRect(x: 120, y: 430, width: 320, height: 60), columns: 1)
      // One wide cell for two things, and nothing between them but a short stroke.
      paper.box(CGRect(x: 120, y: 500, width: 320, height: 44), columns: 1)
      paper.write("Date (YYYY-MM-DD)", .plain(9), at: (123, 511))
      paper.write("Signed at", .plain(9), at: (222, 511))
      paper.box(CGRect(x: 217, y: 516, width: 0.5, height: 28), columns: 1)
      paper.write("City", .plain(8), at: (222, 541))
      paper.write("Prov./Terr./State", .plain(8), at: (368, 541))
    }
  }

  private static func agreementHead(_ paper: Paper, _ number: Int) {
    paper.write("Whitlock & Daughter", .serif(10.5, grey: 0.25), at: (54, 60))
    paper.write("Agreement 2046", .serif(10.5, grey: 0.25), right: (558, 60))
    paper.write("Whitlock & Daughter, 2 Mercer Street", .serif(9.5, grey: 0.35), at: (54, 754))
    paper.write("\(number)", .serif(9.5, grey: 0.35), right: (558, 754))
  }

  private static func agreementFront(_ paper: Paper) {
    agreementHead(paper, 1)
    paper.door(at: CGPoint(x: 60, y: 112))
    paper.write("Rental agreement", .display(42), at: (53, 309))
    let rows = [
      ("The home", "Apartment 3, 14 Alder Lane"), ("From", "Monday, 1 March 2027"),
      ("For", "Twelve months"), ("Rent", "$1,940, due on the first"),
      ("Also included", "One storage room, one cat"),
    ]
    for (index, row) in rows.enumerated() {
      let y = 345 + 29 * CGFloat(index)
      paper.line(54, y, 504, grey: 0.78)
      paper.write(row.0, .italic(11.5, grey: 0.3), at: (54, y + 18.5))
      paper.write(row.1, .serif(14), at: (182, y + 18.5))
    }
    paper.line(54, 490, 504, grey: 0.78)
    paper.paragraph(
      "Edith Whitlock lets the home to Nora Ellis, who will live there and look after it as her own. The deposit equals one month’s rent and is returned within fourteen days of the last.",
      .serif(9.8), in: CGRect(x: 54, y: 516, width: 236, height: 90), leading: 13.4)
    paper.paragraph(
      "Music may be played until nine in the evening. The front door is locked at eleven. Repairs to the windows, the stairs and the heating are the owner’s to arrange and to pay for.",
      .serif(9.8), in: CGRect(x: 319, y: 516, width: 239, height: 90), leading: 13.4)
    paper.fill(CGRect(x: 54, y: 632, width: 504, height: 66), red: 0.945, green: 0.937, blue: 0.91)
    paper.write("Identification of the tenant", .italic(10.5, grey: 0.35), at: (70, 652.5))
    paper.write("Passport 5550104728", .serif(15), at: (70, 680))
    paper.write("Born 9 June 1994", .serif(15), at: (234, 680))
  }

  private static func agreementBack(_ paper: Paper) {
    agreementHead(paper, 2)
    paper.write("What we agreed", .display(31), at: (53, 140))
    let text = [
      "The rent stays the same for the full twelve months. If either of us wants to end the agreement, we write to the other two months before.",
      "The owner may visit after giving a day’s notice. The tenant may paint the walls, provided the colour is one that can be lived with by the next person.",
      "The storage room is the second on the left. The cat is named Olive and may use the garden.",
      "Both of us have read this, and both of us keep a copy.",
    ]
    var y: CGFloat = 180
    for (paragraph, lines) in zip(text, [2, 2, 1, 1]) {
      paper.paragraph(
        paragraph, .serif(12.6), in: CGRect(x: 54, y: y, width: 504, height: 60), leading: 20.4)
      y += CGFloat(lines) * 20.4 + 13.4
    }
    paper.write("The owner", .italic(11, grey: 0.35), at: (54, 573))
    paper.write("The tenant", .italic(11, grey: 0.35), at: (320, 573))
    paper.write("E. Whitlock", .script(33), at: (62, 619))
    for (x, name) in [(54.0, "Edith Whitlock"), (320.0, "Nora Ellis")] {
      paper.line(x, 632, 237, grey: 0.2)
      paper.write(name, .serif(10, grey: 0.25), at: (x, 646.5))
    }
  }

  private static func agreementNotes(_ paper: Paper) {
    for row in 0..<27 { paper.line(0, 42 + 28 * CGFloat(row), 612, grey: 0.88) }
    let lines = [
      "My notes", "Would go to 2,100. Don’t say so.", "Ask about the cello after 8.",
      "Third stair creaks. Like it.", "Deposit by Friday!", "", "Olive needs the window seat.",
    ]
    for (index, line) in lines.enumerated() {
      paper.write(line, .hand(18), at: (56, 66 + 28 * CGFloat(index)))
    }
  }

  /// A month of a bank account.
  public static func statement() -> Data {
    pdf(1) { paper, _ in
      paper.write("Harbour & Vale", .bold(13), at: (54, 62))
      paper.write("1 to 31 January 2027", .plain(8.5, grey: 0.4), right: (558, 61))
      paper.write("Statement", .plain(26), at: (53, 136))
      paper.write("Nora Ellis", .plain(10.5), at: (54, 178))
      paper.write("22 Quill Street, Floor 2", .plain(10.5), at: (54, 194))
      paper.fill(
        CGRect(x: 54, y: 246, width: 504, height: 78), red: 0.93, green: 0.945, blue: 0.955)
      paper.write("Account number", .plain(8.5, grey: 0.4), at: (70, 269))
      paper.write("4471 0092 8835", .bold(15), at: (70, 295))
      paper.write("Balance $6,218.40", .bold(15), at: (218, 295))
      let rows = [
        ("4 Jan", "Winter Garden, recital fee", "+ 850.00"), ("9 Jan", "Pell Strings", "− 64.20"),
        ("12 Jan", "Rent", "− 1,480.00"), ("18 Jan", "Lessons, January", "+ 1,260.00"),
        ("23 Jan", "Corner Grocer", "− 41.75"), ("27 Jan", "City Transit", "− 60.00"),
        ("29 Jan", "Vet, Olive", "− 88.00"),
      ]
      for (index, row) in rows.enumerated() {
        let y = 372 + 34 * CGFloat(index)
        paper.write(row.0, .plain(10.5, grey: 0.35), at: (54, y))
        paper.write(row.1, .plain(10.5), at: (134, y))
        paper.write(row.2, .plain(10.5), right: (558, y))
        paper.line(54, y + 13, 504, grey: 0.85)
      }
    }
  }

  public static func invoice() -> Data {
    pdf(1) { paper, _ in
      paper.write("Invoice", .display(42), at: (53, 102))
      paper.write("No. 118", .plain(10, grey: 0.4), right: (558, 82))
      paper.write("4 January 2027", .plain(10, grey: 0.4), right: (558, 98))
      paper.write("For the Winter Garden", .plain(12), at: (54, 190))
      paper.write("from Nora Ellis, cello", .plain(12), at: (54, 208))
      let rows = [("Recital, 30 December", "$850.00"), ("New strings, receipt attached", "$64.20")]
      for (index, row) in rows.enumerated() {
        let y = 318 + 44 * CGFloat(index)
        paper.line(54, y - 25, 504, grey: 0.85)
        paper.write(row.0, .plain(12), at: (54, y))
        paper.write(row.1, .plain(12), right: (558, y))
      }
      paper.line(54, 380, 504, grey: 0.6)
      paper.write("To pay", .bold(15), at: (54, 410))
      paper.write("$914.20", .bold(15), right: (558, 410))
      paper.write("Thank you for a lovely evening.", .italic(14), at: (54, 728))
    }
  }

  /// A long report, for scrolling. Every page is full and says which one it is.
  public static func report(_ count: Int) -> Data {
    let words = """
      the tenant agrees to pay the sum of one thousand two hundred dollars on the first day of each \
      month and to keep the premises in good repair except for ordinary wear while the owner shall \
      give notice in writing before entering
      """.split(separator: " ")
    return pdf(count) { paper, number in
      paper.write("Part \(number)", .display(31), at: (71, 100))
      paper.write("\(number)", .serif(9.5, grey: 0.35), right: (541, 754))
      var text = ""
      var next = number * 7
      while text.count < 3_300 {
        text += words[(next * 17 + next / 5) % words.count] + (next % 13 == 0 ? ". " : " ")
        next += 1
      }
      paper.paragraph(
        text, .serif(11), in: CGRect(x: 72, y: 130, width: 468, height: 590), leading: 14.5)
      paper.line(72, 738, 468, grey: 0.7)
    }
  }

  /// A drawing on paper so large that a copy with something blacked out can't have it.
  public static func plan() -> Data {
    pdf(1, size: CGSize(width: 2_400, height: 2_400)) { paper, _ in
      paper.write("Ground floor", .plain(60), at: (200, 300))
      paper.box(CGRect(x: 200, y: 400, width: 2_000, height: 1_600), columns: 3)
    }
  }

  /// Any document, locked with a password.
  public static func locked(_ data: Data, password: String) -> Data {
    guard let provider = CGDataProvider(data: data as CFData),
      let document = CGPDFDocument(provider)
    else { return data }
    let locked = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    let options =
      [kCGPDFContextUserPassword: password, kCGPDFContextOwnerPassword: password] as CFDictionary
    guard let consumer = CGDataConsumer(data: locked),
      let context = CGContext(consumer: consumer, mediaBox: &box, options)
    else { return data }
    for number in 1...max(document.numberOfPages, 1) {
      context.beginPDFPage(nil)
      if let page = document.page(at: number) { context.drawPDFPage(page) }
      context.endPDFPage()
    }
    context.closePDF()
    return locked as Data
  }

  /// A page as a camera sees it, as a JPEG.
  public static func photo() -> Data? {
    guard
      let context = CGContext(
        data: nil, width: 1200, height: 1600, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(srgbRed: 0.9, green: 0.88, blue: 0.83, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1200, height: 1600))
    context.scaleBy(x: 1200 / 612, y: 1600 / 816)
    Paper(context, height: 816).write("Photographed page", .serif(30), at: (80, 200))
    return context.makeImage().flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [:])
    }
  }

  private static func pdf(
    _ count: Int, size: CGSize = Papers.size, _ draw: (Paper, Int) -> Void
  ) -> Data {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data),
      let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    for number in 1...count {
      context.beginPDFPage(nil)
      autoreleasepool { draw(Paper(context, height: size.height), number) }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }
}

/// A page to write on. Places are measured from its top left corner, the way a person would.
struct Paper {
  enum Kind {
    case display(CGFloat)
    case serif(CGFloat, grey: CGFloat = 0.1)
    case italic(CGFloat, grey: CGFloat = 0.1)
    case plain(CGFloat, grey: CGFloat = 0.1)
    case bold(CGFloat)
    case script(CGFloat)
    case hand(CGFloat)

    var font: NSFont {
      switch self {
      case .display(let size): DisplayFont.font(size: size)
      case .serif(let size, _): named("Baskerville", size)
      case .italic(let size, _): named("Baskerville-Italic", size)
      case .plain(let size, _): named("AvenirNext-Regular", size)
      case .bold(let size): named("AvenirNext-DemiBold", size)
      case .script(let size): named("SnellRoundhand-Bold", size)
      case .hand(let size): named("BradleyHandITCTT-Bold", size)
      }
    }

    private func named(_ name: String, _ size: CGFloat) -> NSFont {
      NSFont(name: name, size: size) ?? .systemFont(ofSize: size)
    }

    var colour: CGColor {
      switch self {
      case .serif(_, let grey), .italic(_, let grey), .plain(_, let grey):
        CGColor(srgbRed: grey, green: grey * 1.05, blue: grey, alpha: 1)
      case .script, .hand: CGColor(srgbRed: 0.14, green: 0.2, blue: 0.29, alpha: 1)
      case .display, .bold: CGColor(srgbRed: 0.09, green: 0.11, blue: 0.1, alpha: 1)
      }
    }
  }

  private let context: CGContext
  private let height: CGFloat

  init(_ context: CGContext, height: CGFloat) {
    self.context = context
    self.height = height
  }

  private func set(_ text: String, _ kind: Kind, leading: CGFloat? = nil) -> NSAttributedString {
    var facts: [NSAttributedString.Key: Any] = [
      .font: kind.font, .init(kCTForegroundColorAttributeName as String): kind.colour,
    ]
    if case .display(let size) = kind { facts[.kern] = -size * 0.02 }
    if let leading {
      let style = NSMutableParagraphStyle()
      style.minimumLineHeight = leading
      style.maximumLineHeight = leading
      facts[.paragraphStyle] = style
    }
    return NSAttributedString(string: text, attributes: facts)
  }

  func write(_ text: String, _ kind: Kind, at place: (x: CGFloat, y: CGFloat)) {
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: place.x, y: height - place.y)
    CTLineDraw(CTLineCreateWithAttributedString(set(text, kind)), context)
  }

  func write(_ text: String, _ kind: Kind, right place: (x: CGFloat, y: CGFloat)) {
    let line = CTLineCreateWithAttributedString(set(text, kind))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    write(text, kind, at: (place.x - width, place.y))
  }

  func paragraph(_ text: String, _ kind: Kind, in area: CGRect, leading: CGFloat) {
    context.textMatrix = .identity
    let setter = CTFramesetterCreateWithAttributedString(set(text, kind, leading: leading))
    let path = CGPath(
      rect: CGRect(
        x: area.minX, y: height - area.maxY, width: area.width, height: area.height),
      transform: nil)
    CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), context)
  }

  func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, grey: CGFloat = 0.45) {
    context.setFillColor(CGColor(srgbRed: grey, green: grey * 1.02, blue: grey, alpha: 1))
    context.fill(CGRect(x: x, y: height - y - 0.4, width: width, height: 0.8))
  }

  func box(_ area: CGRect, columns: Int) {
    context.setStrokeColor(CGColor(srgbRed: 0.4, green: 0.45, blue: 0.42, alpha: 1))
    context.setLineWidth(0.7)
    let width = area.width / CGFloat(columns)
    for column in 0..<columns {
      context.stroke(
        CGRect(
          x: area.minX + width * CGFloat(column), y: height - area.maxY, width: width,
          height: area.height))
    }
  }

  func fill(_ area: CGRect, red: CGFloat, green: CGFloat, blue: CGFloat) {
    context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
    context.fill(
      CGRect(x: area.minX, y: height - area.maxY, width: area.width, height: area.height))
  }

  /// The house on the letter paper of the agreement, as far as its door.
  func door(at corner: CGPoint) {
    context.saveGState()
    context.translateBy(x: corner.x, y: height - corner.y)
    context.scaleBy(x: 1, y: -1)
    context.setStrokeColor(CGColor(srgbRed: 0.15, green: 0.18, blue: 0.16, alpha: 1))
    context.setLineWidth(0.9)
    for (inset, top) in [(4.0, 0.0), (14.0, 11.0)] {
      context.move(to: CGPoint(x: inset, y: 100))
      context.addLine(to: CGPoint(x: inset, y: 34))
      context.addCurve(
        to: CGPoint(x: 92 - inset, y: 34), control1: CGPoint(x: inset, y: top - 5),
        control2: CGPoint(x: 92 - inset, y: top - 5))
      context.addLine(to: CGPoint(x: 92 - inset, y: 100))
    }
    for y in [44.0, 54.0] { context.addLines(between: [.init(x: 14, y: y), .init(x: 78, y: y)]) }
    context.addLines(between: [.init(x: 46, y: 11), .init(x: 46, y: 100)])
    for end in [(19.0, 30.0), (27.0, 18.0), (65.0, 18.0), (73.0, 30.0)] {
      context.addLines(between: [.init(x: 46, y: 38), .init(x: end.0, y: end.1)])
    }
    context.addRect(CGRect(x: 21, y: 62, width: 18, height: 28))
    context.addRect(CGRect(x: 53, y: 62, width: 18, height: 28))
    context.addLines(between: [.init(x: 0, y: 100), .init(x: 92, y: 100)])
    context.strokePath()
    context.restoreGState()
  }
}
