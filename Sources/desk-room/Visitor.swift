import Foundation

/// How somebody is, as far as a hand, an eye and patience go. Who they are is nobody's business here.
struct Visitor: Decodable {
  struct Size: Decodable { let width, height: Double }
  struct Interruption: Decodable {
    /// Seconds since they sat down.
    let at: Double
    let what: String
  }

  /// Of their Mac's screen, in points. Whoever has *Larger Text* on has fewer of them.
  var screen: Size?
  /// How far the hand is off, in points. Two out of three times it is closer than that.
  var shaky: Double?
  /// How much of the detail a glance keeps, from 0 to 1.
  var glance: Double?
  /// Words read in a minute.
  var reads: Double?
  /// Seconds for each letter.
  var typing: Double?
  /// How many letters of a hundred go wrong.
  var slips: Double?
  /// Seconds that somebody like this usually puts up with, while nothing helps. How many it is today is drawn anew each
  /// time, and only the log knows.
  var patience: Double?
  /// What helps them in daily life: `voice` reads aloud what is under the pointer.
  var aids: [String]?
  var interruptions: [Interruption]?
  /// What the clock of their Mac says when they sit down: `19:40`.
  var clock: String?
  /// Which app opens a PDF from the desktop. With anything else than `margin.` it is only shown.
  var opensPDFs: String?

  static func read(_ id: String, from file: URL) throws -> Visitor {
    let all = try JSONDecoder().decode([String: Visitor].self, from: Data(contentsOf: file))
    guard let one = all[id] else { throw Unknown(id: id) }
    return one
  }

  struct Unknown: Error, CustomStringConvertible {
    let id: String
    var description: String { "nobody by that name: \(id)" }
  }

  // MARK: Chance

  /// Half of the times above 0, and two out of three times closer to it than 1.
  static func chance() -> Double {
    (-2 * log(Double.random(in: Double.ulpOfOne..<1))).squareRoot() * cos(2 * .pi * Double.random(in: 0..<1))
  }

  /// Where the hand lands that aims at a place.
  func landing(at place: CGPoint) -> CGPoint {
    let off = shaky ?? 3
    return CGPoint(x: place.x + Self.chance() * off, y: place.y + Self.chance() * off)
  }

  /// What comes out of the keyboard.
  func typed(_ words: String) -> String {
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm", "1234567890"].map(Array.init)
    var typed = ""
    for letter in words {
      guard Double.random(in: 0..<100) < slips ?? 1.2 else {
        typed.append(letter)
        continue
      }
      let small = Character(letter.lowercased())
      let row = rows.first { $0.contains(small) }
      switch Int.random(in: 0..<4) {
      case 0: break
      case 1: typed += [letter, letter]
      default:
        guard let row, let place = row.firstIndex(of: small) else {
          typed.append(letter)
          continue
        }
        let other = row[place == 0 ? 1 : place == row.count - 1 ? place - 1 : place + (Bool.random() ? 1 : -1)]
        typed += letter.isUppercase ? other.uppercased() : String(other)
      }
    }
    return typed
  }

  /// How somebody says how long it was.
  static func spell(_ seconds: Double) -> String {
    seconds < 60 ? "\(Int(seconds.rounded())) seconds" : "\(Int(seconds) / 60) min \(Int(seconds) % 60) s"
  }
}

/// How much longer somebody stays. It goes with the time, faster while nothing helps or something is in the way, and comes
/// back a little when they have got somewhere.
struct Patience {
  let whole: Double
  private(set) var left: Double

  init(_ usual: Double) {
    whole = usual * exp(0.45 * Visitor.chance())
    left = whole
  }

  enum Went { case somewhere, well, nowhere, wrong }

  mutating func goes(_ seconds: Double, _ went: Went) {
    switch went {
    case .somewhere: left = min(left + whole * 0.08, whole)
    case .well: left -= seconds * 0.3
    case .nowhere: left -= seconds
    case .wrong: left -= seconds * 1.5 + whole * 0.04
    }
  }
}
