import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Finds the numbers that a state knows somebody by: social security, social insurance, national insurance and tax.
///
/// Some can be told by their form alone, such as *987-65-4321*. Others are only nine digits, and then the words beside
/// them have to say it. A phone number, a date or an invoice number isn't taken for one.
enum TaxNumbers {
  // MARK: Words

  /// Short names in capitals only: *ein* and *sin* are words too, and Nino is somebody's name.
  private static let label = PrivateKinds.finder(
    #"\b(?:S\.?I\.?N|T\.?I\.?N|E\.?I\.?N|NINO|NIN|NI (?:no|number)|UTR|TFN|NIF|NIE|NAS|A?TIN)\b"#
      + #"|(?i:\b(?:s\.?s\.?n|itin|social[ \-](?:security|insurance)|national[ \-]insurance|employer[ \-]id(?:entification)?"#
      + #"|tax(?:[ \-]?payer)?(?:['’]s)?[ \-](?:id(?:entification)?|reference|file|registration|number|no)"#
      + #"|assurance sociale|steuer-?(?:id|identifikationsnummer|nummer)|sozialversicherungsnummer)\b)"#)
  /// What says that a number is something else.
  private static let other = PrivateKinds.finder(
    #"(?i)\b(?:phone|telephone|tel|fax|mobile|cell|call|page|pages|date|dated|born|issued|invoice|order|ref|reference"#
      + #"|acc(?:oun)?t|policy|case|claim|booking|serial|part|item|tracking|customer|client|licen[cs]e|passport|vat|gst"#
      + #"|zip|post(?:al)? ?code)\b"#)

  static func isLabel(_ text: String) -> Bool { !PrivateKinds.matches(label, in: text).isEmpty }
  private static func isOther(_ text: String) -> Bool { !PrivateKinds.matches(other, in: text).isEmpty }

  // MARK: In a text

  private static let dash = #"[\-\u2010-\u2015\u2212]"#
  private static let byForm = [
    // Three, two and four digits, also with all but the last hidden. No such number has a part of only zeros.
    #"(?<![\w$€£¥.,/+\-–])(?!000)(?:\d{3}|[xX*•]{3})(\s?"# + dash
      + #"\s?|[ \u00A0])(?!00)(?:\d{2}|[xX*•]{2})\1(?!0000)\d{4}"#
      + #"(?![\w]|[\-–/.,]\d)"#,
    // The British one: two letters that are in use, or the QQ of every example, six digits, and a letter from A to D.
    #"(?<!\w)(?!BG|GB|NK|KN|TN|NT|ZZ)(?:QQ|[A-CEGHJ-PR-TW-Z][A-CEGHJ-NPR-TW-Z]) ?\d{2} ?\d{2} ?\d{2} ?[A-D](?!\w)"#,
  ].map(PrivateKinds.finder)
  /// Eight to thirteen digits however they are parted, with a letter or two around them in some countries.
  private static let digits = PrivateKinds.finder(
    #"(?<![\w$€£¥.,/+\-–])(?:[A-Z]{1,2} ?)?\d(?:(?:\s?"# + dash
      + #"\s?|[ \u00A0.])?\d){7,12}(?:[ \-]?[A-Z])?(?![\w]|[\-–/.,]\d)"#)
  /// The beginning of a phone number in another country: *+44*.
  private static let abroad = PrivateKinds.finder(#"\+\d{1,3}[ .\-]?$"#)
  private static let phone = PrivateKinds.finder(#"^\(?\d{3}\)?[ .\-]\d{3}[ .\-]\d{4}$"#)
  /// As far as a number can stand from the word that says what it is.
  private static let reach = 48

  /// - Parameter dates: Where dates stand in the text.
  static func ranges(in text: String, except dates: [NSRange]) -> [NSRange] {
    let letters = text as NSString
    func before(_ range: NSRange) -> String {
      let start = max(range.location - reach, 0)
      return letters.substring(with: NSRange(location: start, length: range.location - start))
    }
    var found = byForm.flatMap { PrivateKinds.matches($0, in: text) }.filter { range in
      // *Invoice 987-65-4321* says itself that it is something else.
      let words = before(range)
      return PrivateKinds.matches(abroad, in: words).isEmpty && (isLabel(words) || !isOther(words))
    }
    for name in PrivateKinds.matches(label, in: text) {
      let start = name.upperBound
      let rest = NSRange(location: start, length: letters.length - start)
      guard let number = digits?.firstMatch(in: text, range: rest)?.range, number.location - start <= reach else {
        continue
      }
      let between = letters.substring(with: NSRange(location: start, length: number.location - start))
      guard !between.contains(where: \.isNumber), !isOther(between), !isPhone(letters.substring(with: number)),
        !(dates + found).contains(where: { NSIntersectionRange($0, number).length > 0 })
      else { continue }
      found.append(number)
    }
    return found
  }

  private static func isPhone(_ text: String) -> Bool { !PrivateKinds.matches(phone, in: text).isEmpty }

  // MARK: Beside a label

  /// Something with digits, which can be one of the boxes of a number.
  private struct Part {
    let index: Int
    let text: String
    let area: CGRect
    var digits: Int { text.count(where: \.isNumber) }
  }

  /// Which of these belong to a number that a label beside, over or under them says is one. In a form each digit or each
  /// group of them often has a box of its own.
  ///
  /// - Parameters:
  ///   - parts: What may be a number or a piece of one, with what its blank asks for, if that is known.
  ///   - labels: What is printed around them.
  static func rows(
    among parts: [(text: String, area: CGRect, asked: String?)], beside labels: [(text: String, area: CGRect)]
  ) -> [[Int]] {
    let all = parts.enumerated().compactMap { index, part -> Part? in
      let isPart = part.text.allSatisfy { ("0"..."9").contains($0) || "-‐‑‒–—−. ".contains($0) }
      return isPart && !part.area.isEmpty ? Part(index: index, text: part.text, area: part.area) : nil
    }
    var rows: [[Part]] = []
    for part in all.sorted(by: { ($0.area.minX, $0.index) < ($1.area.minX, $1.index) }) {
      let row = rows.firstIndex { row in
        guard let last = row.last else { return false }
        let height = max(last.area.height, part.area.height)
        return abs(last.area.midY - part.area.midY) < height * 0.5 && part.area.minX - last.area.maxX < height * 3.5
      }
      if let row { rows[row].append(part) } else { rows.append([part]) }
    }
    let useful = labels.filter { isLabel($0.text) || isOther($0.text) }
    return rows.compactMap { row in
      let count = row.reduce(0) { $0 + $1.digits }
      // In pieces only the usual nine, or anything in a row of boxes would do.
      guard row.count > 1 ? count == 9 : (8...11).contains(count) && !isPhone(row[0].text) else { return nil }
      let asked = row.compactMap { parts[$0.index].asked }
      if asked.contains(where: isLabel) { return row.map(\.index) }
      guard !asked.contains(where: isOther) else { return nil }
      let area = row.reduce(CGRect.null) { $0.union($1.area) }
      let nearest = useful.compactMap { label in distance(from: label.area, to: area).map { (label.text, $0) } }
        .min { $0.1 < $1.1 }
      return nearest.map { isLabel($0.0) } == true ? row.map(\.index) : nil
    }
  }

  /// How far a label is, if it can be about what stands in an area. One before it on its line comes first, then the one
  /// over it, and then the one under it.
  private static func distance(from label: CGRect, to area: CGRect) -> CGFloat? {
    if abs(label.midY - area.midY) < max(label.height, area.height) * 0.6, label.maxX <= area.minX + 2 {
      let gap = area.minX - label.maxX
      return gap < 220 ? gap : nil
    }
    guard label.minX - 24 < area.maxX, label.maxX > area.minX - 24 else { return nil }
    let isOver = label.midY > area.midY
    let gap = isOver ? label.minY - area.maxY : area.minY - label.maxY
    return gap > -4 && gap < max(label.height * 1.6, 18) ? (isOver ? 1_000 : 2_000) + gap : nil
  }
}
