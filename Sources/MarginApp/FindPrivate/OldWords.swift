import Foundation

/// The old lists that are on every Mac: the words of English, and first names. They say the same on every version of
/// macOS and whatever languages somebody has set, can be asked from any thread, and take no memory to speak of, because
/// the file is only looked into.
struct OldWords: Sendable {
  /// Those of this Mac. A test can say that there are none.
  @TaskLocal static var words = OldWords("words")
  @TaskLocal static var names = OldWords("propernames")

  /// One word on each line, sorted as if there were no capitals. Nil on a Mac without it, or if it can't be read. Then no
  /// word is known, which finds more for nothing and misses no more.
  private let file: Data?
  var isMissing: Bool { file == nil }

  /// The app is in a sandbox, and may read this folder like all others that belong to macOS.
  init(_ name: String) {
    self.init(try? Data(contentsOf: URL(filePath: "/usr/share/dict/\(name)"), options: .alwaysMapped))
  }
  init(_ file: Data?) { self.file = file }

  /// How a word is written in the list.
  struct Entry: Equatable {
    var isSmall = false
    var isLarge = false
  }

  /// - Parameter small: In small letters.
  func entry(_ small: String) -> Entry {
    var entry = Entry()
    guard let file, !small.isEmpty else { return entry }
    let wanted = Array(small.utf8)
    file.withUnsafeBytes { bytes in
      /// Where the line begins that has a byte in it.
      func start(_ place: Int) -> Int {
        var place = place
        while place > 0, bytes[place - 1] != 10 { place -= 1 }
        return place
      }
      func end(_ place: Int) -> Int {
        var place = place
        while place < bytes.count, bytes[place] != 10 { place += 1 }
        return place
      }
      /// Whether a line comes before the word, is the word, or comes after it.
      func order(_ line: Range<Int>) -> Int {
        for (index, byte) in wanted.enumerated() {
          guard line.lowerBound + index < line.upperBound else { return -1 }
          var here = bytes[line.lowerBound + index]
          if (65...90).contains(here) { here += 32 }
          if here != byte { return here < byte ? -1 : 1 }
        }
        return line.count == wanted.count ? 0 : 1
      }
      var (low, high) = (0, bytes.count)
      while low < high {
        let begin = start((low + high) / 2)
        let line = begin..<end(begin)
        if order(line) < 0 { low = min(line.upperBound + 1, bytes.count) } else { high = begin }
      }
      while low < bytes.count {
        let line = low..<end(low)
        guard order(line) == 0 else { break }
        if (65...90).contains(bytes[low]) { entry.isLarge = true } else { entry.isSmall = true }
        low = line.upperBound + 1
      }
    }
    return entry
  }

  /// Whether everybody uses it, also with an ending: *fields*, *agreed*, *living*.
  func hasCommon(_ small: String) -> Bool {
    if Self.newer.contains(small) || small.hasSuffix("s") && Self.newer.contains(String(small.dropLast())) {
      return true
    }
    if entry(small).isSmall { return true }
    for (ending, others) in Self.endings where small.count > ending.count + 2 && small.hasSuffix(ending) {
      let stem = small.dropLast(ending.count)
      for other in others where entry(stem + other).isSmall { return true }
      // *stopped*
      if ending != "s", stem.count > 3, stem.last == stem.dropLast().last, entry(String(stem.dropLast())).isSmall {
        return true
      }
    }
    return false
  }

  /// Everyday words that are newer than the list, which is from 1934, or that a paper of today uses often. Some are in both.
  private static let newer = WordKinds.words(
    """
    antibiotic app astronaut audio backup barcode biodegradable blog bluetooth brainstorm briefing broadband browser burger
    byte caregiver carer checklist checkout childcare childminder chipboard cookie copay counselling counselor cyber
    database decaf deductible desktop digital download ecommerce email emoji ethernet ethnicity fax feedback fibreglass firewall
    flyer freelance freelancer gigabyte gluten hardware healthcare helicopter helpdesk helpline homepage hoodie hospice
    hotline inbox infrastructure internet ibuprofen jeans jetlag keyword kilobyte kilowatt laptop lifestyle login logo
    malware marketing megabyte microchip microwave minibar mobile modem mortgage motorbike multimedia newsletter nylon
    offline online outsourcing overdraft paperback paracetamol paramedic parkway password pasta payroll pediatrician penicillin
    photocopy pixel pizza podcast polyester postcode postgraduate printout processor psychotherapy radar recycling reschedule
    roadmap router scanner screenshot seatbelt server sidewalk skateboard smartphone smartwatch sneaker software spreadsheet
    sunscreen supermarket sushi takeaway teamwork teenager telehealth telemarketing televised television timesheet timeshare
    toner tracksuit transistor tv upgrade upload username vaccinated vegan video vinyl voicemail warranty webcam webinar
    website weekday wellbeing wellness whiteboard widescreen wifi wireless workflow workforce workout workplace worksheet
    workshop workspace yoga zip
    """)

  private static let endings: [(String, [String])] = [
    ("s", [""]), ("es", [""]), ("ies", ["y"]), ("ed", ["", "e"]), ("ied", ["y"]), ("ing", ["", "e"]), ("ly", [""]),
  ]
}
