import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MarginCore

/// A PDF is full of numbers of its own. None of them is what somebody covered, and whatever was left behind is.
struct OwnNumbersTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  /// Every day of the year in six spellings, and everything that is counted from *000000* on.
  private static let numbers: [String] = {
    let calendar = Calendar(identifier: .gregorian)
    let year = calendar.component(.year, from: .now)
    let first = calendar.date(from: DateComponents(timeZone: .gmt, year: year, month: 1, day: 1, hour: 12)) ?? .now
    let days = (0..<366).flatMap { day -> [String] in
      let date = calendar.dateComponents(in: .gmt, from: first.addingTimeInterval(Double(day) * 86_400))
      let (year, month, day) = (
        String(date.year ?? 0), String(format: "%02d", date.month ?? 0), String(format: "%02d", date.day ?? 0)
      )
      return [
        year + month + day, day + month + year, month + day + year, year.suffix(2) + month + day,
        "\(year) \(month) \(day)",
        "\(day) \(month) \(year)", year + month,
      ]
    }
    let counted = (0..<10_000).map { String(format: "%06d", $0) }
    let repeated = (0..<10).flatMap { one in
      (0..<10).map { String(repeating: "\(one)", count: 3) + String(repeating: "\($0)", count: 3) }
    }
    let boxes = ["0 0 0 0 0 0", "1 0 0 1 0 0", "1 0 0 0 1 0", "612 792", "0 0 612 792", "2550 3300", "0000000000"]
    return Array(Set(days + counted + repeated + boxes)).sorted()
  }()

  /// With letters, greys, a gradient, and a picture that has the colours of most screens.
  private func document() throws -> Packet {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    let screen = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let picture = try #require(
      CGContext(
        data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: screen,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    for page in 0..<3 {
      context.beginPDFPage(nil)
      for line in 0..<40 {
        let words = "Line \(line) of MNOPQRSTUV on page \(page), paid in full"
        context.textPosition = CGPoint(x: 72.3, y: 740 - Double(line) * 15.1)
        CTLineDraw(
          CTLineCreateWithAttributedString(Lettering.attributed(words, size: 11, colour: nil)), context)
      }
      let greys = [CGColor(gray: 0.18, alpha: 1), CGColor(gray: 0.24, alpha: 1)] as CFArray
      let steps = try #require(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: greys, locations: nil))
      context.saveGState()
      context.clip(to: CGRect(x: 72, y: 60, width: 200, height: 40))
      context.drawLinearGradient(steps, start: CGPoint(x: 72, y: 60), end: CGPoint(x: 272, y: 60), options: [])
      context.restoreGState()
      for x in 0..<64 {
        picture.setFillColor(CGColor(gray: CGFloat(x) / 255 + 0.15, alpha: 1))
        picture.fill(CGRect(x: x, y: 0, width: 1, height: 64))
      }
      context.draw(try #require(picture.makeImage()), in: CGRect(x: 300, y: 60, width: 60, height: 40))
      context.endPDFPage()
    }
    context.closePDF()
    return Packet(try folder.open(data as Data))
  }

  private func covering(_ text: String) throws -> Packet {
    var packet = try document()
    try packet.add(.blackout(CGRect(x: 60, y: 735, width: 200, height: 20), text: text), to: packet.pages[0].id)
    return packet
  }

  private func said(_ copy: Data, _ words: [String]) -> Set<String> {
    CopyFile(copy).says(words.map { SoughtWords($0) })
  }

  @Test("No number that a copy has of its own is taken for one that was left behind", arguments: [true, false])
  func areNobodys(_ isPictures: Bool) throws {
    let pages = try (isPictures ? covering("Line 0") : document()).pages
    let copy = try Export.data(for: pages)
    #expect(Export.isPicturesOnly(pages) == isPictures)
    let found = said(copy, Self.numbers)
    #expect(found.isEmpty, "\(found.count): \(found.sorted().prefix(20))")
  }

  @Test("Whoever made the colours and the letters isn't somebody who was covered")
  func makersAreNobody() throws {
    let copy = try Export.data(for: document().pages)
    #expect(copy.range(of: Data("/ICCBased".utf8)) != nil)
    let makers = ["Hewlett-Packard Company", "Hewlett-Packard", "Apple Computer", "Adobe Systems", "IEC 61966-2.1"]
    #expect(said(copy, makers).isEmpty)
  }

  @Test(
    "The same numbers are found wherever else they are",
    arguments: [
      "string", "name", "comment", "details", "metadata", "packed", "instructions", "form",
    ])
  func areFoundWhereTheyWereLeft(_ place: String) throws {
    let copy = try Export.data(for: covering("Line 0").pages)
    let numbers = Self.numbers
    let all = numbers.joined(separator: ", ")
    func stream(_ body: Data, _ entries: String) -> Data {
      Data("<< /Length \(body.count) \(entries) >>\nstream\n".utf8) + body + Data("\nendstream".utf8)
    }
    var bytes = copy
    let shown = Data("BT 1 0 0 1 72 700 Tm (\(all)) Tj ET".utf8)
    var object: Data
    switch place {
    case "string": object = Data("(\(all))".utf8)
    case "name":
      object = Data("<< \(numbers.map { "/\($0.replacing(" ", with: "#20")) 1" }.joined(separator: " ")) >>".utf8)
    case "comment": object = Data("null\n% \(all)".utf8)
    case "details":
      object = Data("null".utf8)
      let date = try #require(bytes.range(of: Data("/Producer (".utf8)))
      bytes.insert(contentsOf: Data("\(all) ".utf8), at: date.upperBound)
    case "metadata": object = stream(Data("<x>\(all)</x>".utf8), "/Type /Metadata /Subtype /XML")
    case "packed":
      let packed = try (Data(all.utf8) as NSData).compressed(using: .zlib) as Data
      object = stream(Data([0x78, 0x9C]) + packed, "/Filter /FlateDecode")
    case "instructions":
      object = Data("<< /Type /Page /Contents 901 0 R >>\nendobj\n901 0 obj\n".utf8) + stream(shown, "")
    default: object = stream(shown, "/Type /XObject /Subtype /Form /BBox [0 0 612 792]")
    }
    let table = try #require(bytes.range(of: Data("xref\n".utf8)))
    bytes.insert(contentsOf: Data("900 0 obj\n".utf8) + object + Data("\nendobj\n".utf8), at: table.lowerBound)
    // A space in a name is written in another way.
    let wanted = place == "name" ? numbers.filter { !$0.contains(" ") } : numbers
    #expect(said(bytes, wanted) == Set(wanted))
  }

  /// Two dark greys beside each other are *000111* as digits.
  @Test("A list of colours says nothing, and what follows it does")
  func listOfColours() {
    func says(_ object: String) -> Bool {
      CopyFile(Data("%PDF-1.3\n1 0 obj\n\(object)\nendobj\n".utf8)).contains("000111")
    }
    for base in ["/DeviceRGB", "[ /ICCBased 9 0 R ]", "8 0 R"] {
      #expect(!says("[ /Indexed \(base) 1 <303030313131> ]") && !says("[ /Indexed \(base) 1 (000111) ]"))
      #expect(says("<< /A [ /Indexed \(base) 1 7 0 R ] /B (000111) >>"))
      #expect(says("<< /A [ /Indexed \(base) 1 <00> ] /B <303030313131> >>"))
    }
  }

  @Test("A copy goes on the day that the covered number names", arguments: [false, true])
  func goesToday(_ isMonth: Bool) throws {
    let today = Date.now.ISO8601Format(.iso8601(timeZone: .gmt).year().month().day()).replacing("-", with: "")
    for number in [isMonth ? String(today.prefix(6)) : today, "000002", "000000"] {
      let packet = try covering(number)
      let copy = try Export.data(for: packet.pages)
      #expect(throws: Never.self) {
        try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet)))
      }
    }
  }

  @Test("What somebody called a colour profile is looked at")
  func nameOfAProfile() throws {
    let screen = try #require(CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() as Data?)
    let name = try #require(screen.range(of: Data("sRGB IEC61966-2.1".utf8)))
    var own = screen
    own.replaceSubrange(name, with: Data("Nora Ellis Screen".utf8))
    let names = try #require(own.namesOfProfile)
    #expect(names.range(of: Data("Nora Ellis".utf8)) != nil && names.range(of: Data("Hewlett".utf8)) == nil)
    #expect(Data("Nora Ellis".utf8).namesOfProfile == nil && own.prefix(140).namesOfProfile == nil)
  }
}
